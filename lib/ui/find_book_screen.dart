import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../books/importer.dart';
import '../search/ai_web_search.dart';
import '../search/book_download.dart';
import '../search/book_search.dart';
import '../services/app_services.dart';
import '../web/browser_fetcher.dart';
import '../web/page_fetcher.dart';
import 'add_link_screen.dart';
import 'book_index_screen.dart';
import 'reader_screen.dart';
import 'widgets/book_cover.dart';

/// Type a novel's name. If lightnovel.to has it, tapping it reads the first
/// chapter and starts the audiobook (later chapters follow the "next"
/// links). If it doesn't, the search goes on to free libraries and offers
/// a downloadable version to import.
class FindBookScreen extends StatefulWidget {
  const FindBookScreen({super.key});

  @override
  State<FindBookScreen> createState() => _FindBookScreenState();
}

/// Language filter for the displayed hits. Defaults to [all] (no filtering).
/// A null hit language means "unknown" (most sources don't report one), so
/// unknown passes the EN filter; TE is strict (only `te` hits) because that
/// is exactly what Telugu Wikisource results carry.
enum _LangFilter { all, en, te }

class _FindBookScreenState extends State<FindBookScreen> {
  final _s = AppServices.instance;
  final _http = http.Client();
  final _query = TextEditingController();

  FindResult? _result;
  bool _searching = false;
  String _lastQuery = '';

  /// Recent searches, newest first, capped at 8. In-memory only: gone when
  /// the screen is closed.
  final _recent = <String>[];

  _LangFilter _lang = _LangFilter.all;

  /// Downloads looked up on request while the novel *is* on lightnovel.to.
  List<SearchHit> _moreDownloads = const [];
  bool _loadingMore = false;

  String? _aiError;
  bool _aiSearching = false;
  List<SearchHit> _aiHits = const [];

  @override
  void dispose() {
    _query.dispose();
    _http.close();
    super.dispose();
  }

  /// Plain download first; sites that refuse it go through the in-app
  /// browser engine.
  Future<FetchedPage> _fetch(Uri url) async {
    try {
      return await _s.fetcher.fetch(url);
    } on SiteBlockedError {
      return fetchWithBrowser(url);
    }
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.length < 2 || _searching) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _result = null;
      _moreDownloads = const [];
      _aiHits = const [];
      _aiError = null;
      _lastQuery = q;
      _recent.remove(q);
      _recent.insert(0, q);
      if (_recent.length > 8) _recent.removeRange(8, _recent.length);
    });
    final result =
        await findBook(q, LightNovelSource(_fetch), downloadSourcesFor(q, _http));
    if (!mounted) return;
    setState(() {
      _result = result;
      _searching = false;
    });
  }

  Future<void> _searchDownloads() async {
    setState(() => _loadingMore = true);
    final r = await searchAll(_lastQuery, downloadSourcesFor(_lastQuery, _http));
    if (!mounted) return;
    setState(() {
      _moreDownloads = r.hits;
      _loadingMore = false;
      if (r.hits.isEmpty) {
        _result = FindResult(_result!.online, const [], false,
            {..._result!.failures, ...r.failures});
      }
    });
    if (r.hits.isEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No free downloadable version was found.')));
    }
  }

  Future<void> _askAi() async {
    setState(() {
      _aiSearching = true;
      _aiError = null;
    });
    try {
      final hits = await AiWebSearch(_s.settings.apiKey!).search(_lastQuery);
      if (!mounted) return;
      setState(() {
        _aiHits = hits;
        if (hits.isEmpty) _aiError = 'The AI found nowhere to read this free.';
      });
    } on SearchError catch (e) {
      if (mounted) setState(() => _aiError = '$e');
    } finally {
      if (mounted) setState(() => _aiSearching = false);
    }
  }

  Future<void> _choose(SearchHit hit) {
    if (hit.isDownload) return _download(hit);
    if (hit.needsReview) return _openForReview(hit);
    return _readOnline(hit);
  }

  /// Same destination as [openAddLink] in library_screen.dart (kept local
  /// to avoid a library_screen <-> find_book_screen import cycle).
  Future<void> _openAddLink() {
    return Navigator.push(context,
        MaterialPageRoute(builder: (_) => const AddLinkScreen()));
  }

  Future<void> _showOnlineInfo() {
    return showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('About “Read online”',
                  style: Theme.of(c).textTheme.titleMedium),
              const SizedBox(height: 8),
              const Text(
                'These books come from lightnovel.to, a web-novel index '
                '(fan translations included). Rights vary by title: some are '
                'official, many are not, and pages can change or disappear. '
                'If a book you own the rights to appears there and should '
                'not, contact that site directly.',
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.tonal(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Close'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _passesLang(SearchHit h) => switch (_lang) {
        _LangFilter.all => true,
        _LangFilter.en => h.language == null || h.language == 'en',
        _LangFilter.te => h.language == 'te',
      };

  /// Runs [work] under a dialog whose text [work] can update.
  Future<T?> _withProgress<T>(String start, String? note,
      Future<T> Function(ValueNotifier<String> status,
              ValueNotifier<double?> fraction)
          work) async {
    final status = ValueNotifier(start);
    final fraction = ValueNotifier<double?>(null);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder(
              valueListenable: fraction,
              builder: (_, value, _) => LinearProgressIndicator(value: value),
            ),
            const SizedBox(height: 14),
            ValueListenableBuilder(
                valueListenable: status, builder: (_, t, _) => Text(t)),
            if (note != null)
              Padding(
                  padding: const EdgeInsets.only(top: 8), child: Text(note)),
          ],
        ),
      ),
    );
    try {
      return await work(status, fraction);
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // progress dialog
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text("Couldn't get this book"),
            content: Text('$e'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('OK')),
            ],
          ),
        );
      }
      return null;
    }
  }

  /// The direct pipeline: find the first chapter, read it, put the novel on
  /// the shelf and start listening. Later chapters are fetched as you go.
  Future<void> _readOnline(SearchHit hit) async {
    final started = await _withProgress<bool>(
        'Finding the first chapter…', null, (status, _) async {
      final url = await hit.firstChapter!();
      status.value = 'Reading the first chapter…';
      final page = await _fetch(url);
      final chapter = (await _s
              .extractor()
              .extractChapters(page.html, page.url, split: false))
          .first;
      if (chapter.paragraphs.isEmpty) {
        throw const SearchError('No story text was found on that page.');
      }
      final isNew = !_s.library.books
          .any((b) => b.chapters.any((c) => c.url == chapter.url));
      final book = await _s.library.addFromChapter(chapter,
          continuous: _s.settings.continuousByDefault);
      if (isNew) {
        book.title = hit.title;
        await _s.library.save();
      }
      status.value = 'Starting the audiobook…';
      await _s.reader.open(book);
      return true;
    });
    if (started != true || !mounted) return;
    Navigator.pop(context); // progress dialog
    await Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => const ReaderScreen()));
  }

  /// AI suggestions go through the add-link screen, which shows what will
  /// be read before anything is saved.
  Future<void> _openForReview(SearchHit hit) async {
    final url = await _withProgress<Uri>(
        'Opening the page…', null, (_, _) => hit.firstChapter!());
    if (url == null || !mounted) return;
    Navigator.pop(context); // progress dialog
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => AddLinkScreen(initialUrl: url)));
  }

  Future<void> _download(SearchHit hit) async {
    final book = await _withProgress<dynamic>(
      'Downloading "${hit.title}"…',
      hit.source == 'Wikisource'
          ? 'Wikisource builds the book as you ask, which can take up to a '
              'minute.'
          : null,
      (status, fraction) async {
        final bytes = await downloadBook(hit.downloadUrl!, _http,
            onProgress: (f) => fraction.value = f);
        fraction.value = null;
        status.value = 'Finding the chapters…';
        return importBook(_s.library, epubFileName(hit.title), bytes,
            onStatus: (t) => status.value = t);
      },
    );
    if (book == null || !mounted) return;
    Navigator.pop(context); // progress dialog
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => BookIndexScreen(book: book)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final result = _result;
    final hasKey = _s.settings.hasApiKey;
    final allDownloads = result == null
        ? const <SearchHit>[]
        : [...result.downloads, ..._moreDownloads];
    final online =
        result == null ? const <SearchHit>[] : result.online.where(_passesLang).toList();
    final downloads = allDownloads.where(_passesLang).toList();
    final aiHits = _aiHits.where(_passesLang).toList();
    final failures = result?.failures ?? const <String, String>{};
    final empty = result != null &&
        online.isEmpty &&
        downloads.isEmpty &&
        aiHits.isEmpty &&
        !_searching;

    return Scaffold(
      appBar: AppBar(title: const Text('Find a book')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          TextField(
            controller: _query,
            autofocus: true,
            style: theme.textTheme.titleMedium,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Novel or book name',
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _query.clear();
                        setState(() {});
                      },
                    ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              onPressed: _searching ? null : _search,
              icon: const Icon(Icons.search),
              label: const Text('Search'),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Looks on lightnovel.to first and reads it chapter by chapter. '
            "If it isn't there, looks for a free download.",
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (_recent.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Recent',
                style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in _recent)
                  ActionChip(
                    label: Text(r),
                    onPressed: _searching
                        ? null
                        : () {
                            _query.text = r;
                            _search();
                          },
                  ),
              ],
            ),
          ],
          if (result != null) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<_LangFilter>(
                segments: const [
                  ButtonSegment(value: _LangFilter.all, label: Text('All')),
                  ButtonSegment(value: _LangFilter.en, label: Text('EN')),
                  ButtonSegment(value: _LangFilter.te, label: Text('TE')),
                ],
                selected: {_lang},
                onSelectionChanged: (s) => setState(() => _lang = s.first),
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size(0, 48)),
                ),
                showSelectedIcon: false,
              ),
            ),
          ],
          if (_searching) ...[
            // The search API only returns when every source has answered,
            // so per-source progress is not available: one bar for the
            // whole search.
            const SizedBox(height: 24),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(
              'Searching lightnovel.to, then the free libraries…',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          if (result != null && !_searching) ...[
            if (online.isNotEmpty) ...[
              _SectionHeader(text: 'Read online', onInfo: _showOnlineInfo),
              for (final h in online) _HitTile(hit: h, onTap: _choose),
            ],
            if (result.rerouted)
              Padding(
                padding: const EdgeInsets.only(top: 20),
                child: Text(
                  downloads.isEmpty
                      ? "“$_lastQuery” isn't on lightnovel.to, and no free "
                          'download was found either.'
                      : "“$_lastQuery” isn't on lightnovel.to, so here are "
                          'free downloads.',
                  style: theme.textTheme.bodyLarge,
                ),
              ),
            if (downloads.isNotEmpty) ...[
              const _SectionHeader(text: 'Free ebooks'),
              for (final entry in _groupBySource(downloads).entries) ...[
                _SourceLabel(entry.key),
                for (final h in entry.value) _HitTile(hit: h, onTap: _choose),
              ],
            ],
            if (result.online.isNotEmpty && _moreDownloads.isEmpty) ...[
              const SizedBox(height: 12),
              _loadingMore
                  ? const Center(child: CircularProgressIndicator())
                  : SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: TextButton.icon(
                        onPressed: _searchDownloads,
                        icon: const Icon(Icons.download),
                        label:
                            const Text('Look for a free download instead'),
                      ),
                    ),
            ],
            if (aiHits.isNotEmpty) ...[
              const _SectionHeader(text: 'Suggested by the AI'),
              for (final h in aiHits) _HitTile(hit: h, onTap: _choose),
            ],
            for (final f in failures.entries)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          "${f.key} didn't answer (${f.value}). "
                          'The other sources still work — retry to ask it again.',
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton(
                          onPressed: _searching ? null : _search,
                          child: const Text('Retry'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (empty && failures.isEmpty) ...[
              const SizedBox(height: 32),
              Icon(Icons.search_off,
                  size: 48, color: scheme.onSurfaceVariant),
              const SizedBox(height: 12),
              Text(
                'No match. Try the author\'s name, or paste a link.',
                style: theme.textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: _openAddLink,
                  icon: const Icon(Icons.add_link),
                  label: const Text('Add a web link'),
                ),
              ),
            ],
            if (empty && hasKey) ...[
              const SizedBox(height: 16),
              _AiCard(
                busy: _aiSearching,
                error: _aiError,
                onSearch: _askAi,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Groups hits by source, keeping the order the first hit of each source
/// appeared in.
Map<String, List<SearchHit>> _groupBySource(List<SearchHit> hits) {
  final groups = <String, List<SearchHit>>{};
  for (final h in hits) {
    groups.putIfAbsent(h.source, () => []).add(h);
  }
  return groups;
}

class _SectionHeader extends StatelessWidget {
  final String text;
  final VoidCallback? onInfo;

  const _SectionHeader({required this.text, this.onInfo});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = onInfo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 0, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(text.toUpperCase(),
                style: theme.textTheme.labelMedium?.copyWith(
                    letterSpacing: 1.4,
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700)),
          ),
          if (info != null)
            IconButton(
              tooltip: 'About this section',
              icon: const Icon(Icons.info_outline),
              onPressed: info,
            ),
        ],
      ),
    );
  }
}

class _SourceLabel extends StatelessWidget {
  final String source;

  const _SourceLabel(this.source);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 2),
      child: Text(source,
          style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant)),
    );
  }
}

class _HitTile extends StatelessWidget {
  final SearchHit hit;
  final Future<void> Function(SearchHit) onTap;

  const _HitTile({required this.hit, required this.onTap});

  /// SearchHit only carries a chapter-count note (and no file size), so the
  /// detail line is the note plus an EPUB tag for downloads.
  String? _detailLine() {
    final parts = [
      if (hit.isDownload) 'EPUB',
      if (hit.note != null) hit.note!,
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final coverUrl = hit.coverUrl;
    final cover = coverUrl == null
        ? BookCover(title: hit.title, width: 52)
        : ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              '$coverUrl',
              width: 52,
              height: 78,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  BookCover(title: hit.title, width: 52),
            ),
          );
    final lang = hit.language;
    final detail = _detailLine();
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => onTap(hit),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cover,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(hit.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall),
                    if (hit.author != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(hit.author!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Chip(
                          label: Text(hit.source),
                          visualDensity: VisualDensity.compact,
                        ),
                        if (lang != null)
                          Chip(
                            label: Text(lang.toUpperCase()),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                    if (detail != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                      ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 48,
                      child: FilledButton.tonalIcon(
                        onPressed: () => onTap(hit),
                        icon: Icon(hit.isDownload
                            ? Icons.download
                            : Icons.headphones),
                        label:
                            Text(hit.isDownload ? 'Download' : 'Read'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// For novels neither lightnovel.to nor the free libraries have: ask Claude
/// to search the whole web. Only shown when the user has an API key.
class _AiCard extends StatelessWidget {
  final bool busy;
  final String? error;
  final VoidCallback onSearch;

  const _AiCard({required this.busy, required this.error, required this.onSearch});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text("Still can't find it?", style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text(
              'Let Claude search the web for a place to read it free online. '
              'Uses your Claude (Anthropic) API key and costs a few cents.',
            ),
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(error!,
                  style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 12),
            if (busy)
              const Row(children: [
                SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 3)),
                SizedBox(width: 12),
                Text('Searching the web…'),
              ])
            else
              SizedBox(
                height: 48,
                child: FilledButton.tonalIcon(
                  onPressed: onSearch,
                  icon: const Icon(Icons.travel_explore),
                  label: const Text('Search the web with AI'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
