import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_services.dart';
import '../services/share_intents.dart';
import '../web/chapter_extractor.dart';
import '../web/page_fetcher.dart';
import 'book_index_screen.dart';
import 'browser_screen.dart';
import 'reader_screen.dart';

/// Paste (or share in) a chapter link → see what will be read → Listen.
class AddLinkScreen extends StatefulWidget {
  final Uri? initialUrl;

  const AddLinkScreen({super.key, this.initialUrl});

  @override
  State<AddLinkScreen> createState() => _AddLinkScreenState();
}

class _AddLinkScreenState extends State<AddLinkScreen> {
  final _url = TextEditingController();
  String? _busy;
  String? _error;
  bool _blocked = false;
  ExtractedChapter? _chapter;

  /// The chapters found on the page: one, or several when the page holds a
  /// whole book (cut at its contents list or "Chapter N" headings).
  List<ExtractedChapter> _parts = const [];

  /// The page HTML, kept so "Re-check with AI" needn't download it again.
  FetchedPage? _page;

  @override
  void initState() {
    super.initState();
    if (widget.initialUrl != null) {
      _url.text = '${widget.initialUrl}';
      WidgetsBinding.instance.addPostFrameCallback((_) => _find());
    } else {
      _pasteIfLink();
    }
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _pasteIfLink() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final link = firstLink(clip?.text);
    if (link != null && _url.text.isEmpty && mounted) {
      setState(() => _url.text = '$link');
    }
  }

  Uri? get _parsedUrl {
    final link = firstLink(_url.text) ??
        firstLink('https://${_url.text.trim()}');
    return link;
  }

  Future<void> _find({bool forceAi = false}) async {
    final url = _parsedUrl;
    if (url == null) {
      setState(() => _error = 'That doesn\'t look like a web address.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _blocked = false;
      if (!forceAi) {
        _chapter = null;
        _parts = const [];
      }
      _busy = 'Downloading the page…';
    });
    final s = AppServices.instance;
    try {
      final page = forceAi && _page != null ? _page! : await s.fetcher.fetch(url);
      await _extract(page, forceAi: forceAi);
    } on SiteBlockedError catch (e) {
      setState(() {
        _blocked = true;
        _error = '$e';
      });
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _extract(FetchedPage page, {bool forceAi = false}) async {
    final s = AppServices.instance;
    setState(() {
      _page = page;
      _busy = s.settings.hasApiKey &&
              (forceAi || s.recipes.forHost(page.url.host) == null)
          ? 'Finding the story with AI…'
          : 'Finding the story…';
    });
    final parts =
        await s.extractor().extractChapters(page.html, page.url, forceAi: forceAi);
    if (mounted) {
      setState(() {
        _parts = parts;
        _chapter = parts.first;
      });
    }
  }

  Future<void> _openBrowser() async {
    final url = _parsedUrl;
    final page = await Navigator.push<FetchedPage>(context,
        MaterialPageRoute(builder: (_) => BrowserScreen(initialUrl: url)));
    if (page == null || !mounted) return;
    setState(() {
      _url.text = '${page.url}';
      _error = null;
      _blocked = false;
      _busy = 'Finding the story…';
    });
    try {
      await _extract(page);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _listen() async {
    final s = AppServices.instance;
    if (_parts.length > 1) {
      // A page that held several chapters: pick one from the chapter list.
      final book = await s.library.addFromParts(_parts,
          continuous: s.settings.continuousByDefault);
      if (!mounted) return;
      await Navigator.pushReplacement(context,
          MaterialPageRoute(builder: (_) => BookIndexScreen(book: book)));
      return;
    }
    final book = await s.library.addFromChapter(_chapter!,
        continuous: s.settings.continuousByDefault);
    await s.reader.open(book);
    if (!mounted) return;
    await Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => const ReaderScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final chapter = _chapter;
    return Scaffold(
      appBar: AppBar(title: const Text('Add web link')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _find(),
            decoration: InputDecoration(
              labelText: 'Chapter link',
              hintText: 'https://…',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'Paste',
                icon: const Icon(Icons.content_paste),
                onPressed: () async {
                  final clip = await Clipboard.getData(Clipboard.kTextPlain);
                  final link = firstLink(clip?.text);
                  if (link != null) setState(() => _url.text = '$link');
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy == null ? () => _find() : null,
                  icon: const Icon(Icons.auto_stories),
                  label: const Text('Find the story'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _busy == null ? _openBrowser : null,
                icon: const Icon(Icons.public),
                label: const Text('Browser'),
              ),
            ],
          ),
          if (!s.settings.hasApiKey) ...[
            const SizedBox(height: 8),
            Text(
              'Tip: add your Anthropic API key in Settings so AI can skip '
              'author notes and other clutter on new sites.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 16),
          if (_busy != null)
            Row(children: [
              const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 12),
              Text(_busy!),
            ]),
          if (_error != null) ...[
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (_blocked) ...[
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: _openBrowser,
                icon: const Icon(Icons.public),
                label: const Text('Open in the built-in browser'),
              ),
            ],
          ],
          if (chapter != null && _busy == null) _preview(context, chapter),
        ],
      ),
    );
  }

  Widget _preview(BuildContext context, ExtractedChapter ch) {
    final theme = Theme.of(context);
    final s = AppServices.instance;
    final many = _parts.length > 1;
    final words = many ? _parts.fold(0, (n, c) => n + c.wordCount) : ch.wordCount;
    final minutes = (words / 160).ceil();
    final nextFound = (many ? _parts.last.next : ch.next) != null;
    String short(String t) => t.length <= 140 ? t : '${t.substring(0, 140)}…';
    final (methodLabel, methodIcon) = switch (ch.method) {
      ExtractMethod.ai => ('Found by AI (Claude Haiku)', Icons.auto_awesome),
      ExtractMethod.siteRecipe => ('Saved pattern for this site', Icons.bookmark_added),
      ExtractMethod.heuristic => ('Basic detection', Icons.rule),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(ch.title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              Chip(avatar: Icon(methodIcon, size: 18), label: Text(methodLabel)),
              if (many)
                Chip(
                    avatar: const Icon(Icons.list, size: 18),
                    label: Text('${_parts.length} chapters found')),
              Chip(label: Text('$words words · ~$minutes min')),
              Chip(
                avatar: Icon(nextFound ? Icons.check : Icons.close, size: 18),
                label: Text(nextFound ? 'Next chapter found' : 'No next link'),
              ),
            ]),
            if (many) ...[
              const SizedBox(height: 12),
              Text('Chapters', style: theme.textTheme.labelMedium),
              for (final (i, c) in _parts.take(8).indexed)
                Text('${i + 1}. ${short(c.title)}',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              if (_parts.length > 8) Text('… and ${_parts.length - 8} more'),
            ],
            if (ch.note != null) ...[
              const SizedBox(height: 8),
              Text(ch.note!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 12),
            Text('Starts', style: theme.textTheme.labelMedium),
            Text(short(ch.paragraphs.first)),
            const SizedBox(height: 8),
            Text('Ends', style: theme.textTheme.labelMedium),
            Text(short(ch.paragraphs.last)),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: AppServices.instance.voice.installed ? _listen : null,
                    icon: const Icon(Icons.headphones),
                    label: const Text('Listen'),
                  ),
                ),
                if (s.settings.hasApiKey && ch.method != ExtractMethod.ai) ...[
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => _find(forceAi: true),
                    child: const Text('Re-check with AI'),
                  ),
                ],
              ],
            ),
            if (!AppServices.instance.voice.installed)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Download the voice on the home screen first.',
                    style: theme.textTheme.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}
