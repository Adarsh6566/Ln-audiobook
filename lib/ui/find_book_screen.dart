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

/// Type a novel's name. If lightnovel.to has it, tapping it reads the first
/// chapter and starts the audiobook (later chapters follow the "next"
/// links). If it doesn't, the search goes on to free libraries and offers
/// a downloadable version to import.
class FindBookScreen extends StatefulWidget {
  const FindBookScreen({super.key});

  @override
  State<FindBookScreen> createState() => _FindBookScreenState();
}

class _FindBookScreenState extends State<FindBookScreen> {
  final _s = AppServices.instance;
  final _http = http.Client();
  final _query = TextEditingController();

  FindResult? _result;
  bool _searching = false;
  String _lastQuery = '';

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
    final downloads = result == null
        ? const <SearchHit>[]
        : [...result.downloads, ..._moreDownloads];
    return Scaffold(
      appBar: AppBar(title: const Text('Find a book')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'Novel or book name',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'Search',
                icon: const Icon(Icons.search),
                onPressed: _search,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Looks on lightnovel.to first and reads it chapter by chapter. '
            "If it isn't there, looks for a free download.",
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          if (_searching)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (result != null) ...[
            if (result.online.isNotEmpty) ...[
              const _Heading('On lightnovel.to · read chapter by chapter'),
              for (final h in result.online) _HitTile(hit: h, onTap: _choose),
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
              const _Heading('Free downloads'),
              for (final h in downloads) _HitTile(hit: h, onTap: _choose),
            ],
            if (result.online.isNotEmpty && _moreDownloads.isEmpty) ...[
              const SizedBox(height: 12),
              _loadingMore
                  ? const Center(child: CircularProgressIndicator())
                  : TextButton.icon(
                      onPressed: _searchDownloads,
                      icon: const Icon(Icons.download),
                      label: const Text('Look for a free download instead'),
                    ),
            ],
            if (_aiHits.isNotEmpty) ...[
              const _Heading('Suggested by the AI'),
              for (final h in _aiHits) _HitTile(hit: h, onTap: _choose),
            ],
            for (final f in result.failures.entries)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text("${f.key} didn't answer: ${f.value}",
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.error)),
              ),
            if (result.online.isEmpty && downloads.isEmpty) ...[
              const SizedBox(height: 16),
              _AiCard(
                hasKey: _s.settings.hasApiKey,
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

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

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

class _HitTile extends StatelessWidget {
  final SearchHit hit;
  final Future<void> Function(SearchHit) onTap;

  const _HitTile({required this.hit, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lang = hit.language;
    return Card(
      child: ListTile(
        onTap: () => onTap(hit),
        leading: SizedBox(
          width: 40,
          child: hit.coverUrl == null
              ? Icon(Icons.menu_book, color: scheme.primary)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Image.network('${hit.coverUrl}',
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          Icon(Icons.menu_book, color: scheme.primary)),
                ),
        ),
        title: Text(hit.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            if (hit.author != null) hit.author!,
            hit.source + (lang == null ? '' : ' · ${lang.toUpperCase()}'),
            if (hit.note != null) hit.note!,
          ].join('\n'),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        isThreeLine: hit.author != null || hit.note != null,
        trailing: Icon(hit.isDownload ? Icons.download : Icons.headphones),
      ),
    );
  }
}

/// For novels neither lightnovel.to nor the free libraries have: ask Claude
/// to search the whole web.
class _AiCard extends StatelessWidget {
  final bool hasKey;
  final bool busy;
  final String? error;
  final VoidCallback onSearch;

  const _AiCard(
      {required this.hasKey,
      required this.busy,
      required this.error,
      required this.onSearch});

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
            Text(
              hasKey
                  ? 'Let the AI search the web for a place to read it free '
                      'online. Uses your Anthropic API key (a few cents).'
                  : 'Add an Anthropic API key in Settings and the AI can '
                      'search the whole web for niche web novels.',
              style: theme.textTheme.bodyMedium,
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
              FilledButton.tonalIcon(
                onPressed: hasKey ? onSearch : null,
                icon: const Icon(Icons.travel_explore),
                label: const Text('Search the web with AI'),
              ),
          ],
        ),
      ),
    );
  }
}
