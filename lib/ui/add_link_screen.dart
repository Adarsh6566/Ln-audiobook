import '../ai/ai_types.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_services.dart';
import '../services/share_intents.dart';
import '../web/chapter_extractor.dart';
import '../web/page_fetcher.dart';
import 'book_index_screen.dart';
import 'browser_screen.dart';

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

  /// Whether the share-prefill banner is still showing.
  bool _showSharedBanner = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialUrl != null) {
      _url.text = '${widget.initialUrl}';
      _showSharedBanner = true;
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
    final link =
        firstLink(_url.text) ?? firstLink('https://${_url.text.trim()}');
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
      final page =
          forceAi && _page != null ? _page! : await s.fetcher.fetch(url);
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
      _busy = s.ai.isAvailable(AiFeature.chapterFinding) &&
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
      final book = await s.library
          .addFromParts(_parts, continuous: s.settings.continuousByDefault);
      if (!mounted) return;
      await Navigator.pushReplacement(context,
          MaterialPageRoute(builder: (_) => BookIndexScreen(book: book)));
      return;
    }
    final book = await s.library.addFromChapter(_chapter!,
        continuous: s.settings.continuousByDefault);
    if (!mounted) return;
    // The chapter index first (it reads the rest of the novel's chapter
    // list); the pasted chapter is already saved. Nothing plays.
    await Navigator.pushReplacement(context,
        MaterialPageRoute(builder: (_) => BookIndexScreen(book: book)));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppServices.instance;
    final chapter = _chapter;
    final busy = _busy != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Add web link')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_showSharedBanner) ...[
            _SharedBanner(onClose: () => setState(() => _showSharedBanner = false)),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _find(),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Chapter link',
              hintText: 'https://…',
              border: const OutlineInputBorder(),
              suffixIcon: _url.text.isEmpty
                  ? IconButton(
                      tooltip: 'Paste',
                      icon: const Icon(Icons.content_paste),
                      onPressed: () async {
                        final clip =
                            await Clipboard.getData(Clipboard.kTextPlain);
                        final link = firstLink(clip?.text);
                        if (link != null) {
                          setState(() => _url.text = '$link');
                        }
                      },
                    )
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _url.clear()),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed: busy ? null : () => _find(),
              icon: const Icon(Icons.auto_stories),
              label: const Text('Find the story'),
            ),
          ),
          const SizedBox(height: 16),
          if (_busy != null)
            Row(children: [
              const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2)),
              const SizedBox(width: 12),
              Expanded(child: Text(_busy!)),
            ]),
          if (_error != null && !_blocked) ...[
            const SizedBox(height: 8),
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          if (_blocked) ...[
            const SizedBox(height: 8),
            _BlockedBanner(
              detail: _error,
              onOpenBrowser: _openBrowser,
            ),
          ],
          if (chapter != null && _busy == null) ...[
            const SizedBox(height: 8),
            if (_parts.length > 1)
              _MultiChapterNotice(count: _parts.length),
            if (_parts.length > 1) const SizedBox(height: 8),
            _preview(context, chapter),
          ],
          if (!s.ai.isAvailable(AiFeature.chapterFinding)) ...[
            const SizedBox(height: 16),
            Text(
              'Tip: set up an AI provider in Settings → AI Providers so AI can '
              'skip author notes and other clutter on new sites.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _preview(BuildContext context, ExtractedChapter ch) {
    final theme = Theme.of(context);
    final s = AppServices.instance;
    final many = _parts.length > 1;
    final words =
        many ? _parts.fold(0, (n, c) => n + c.wordCount) : ch.wordCount;
    final nextFound = (many ? _parts.last.next : ch.next) != null;
    final joined = ch.paragraphs.join('\n\n');
    final excerpt =
        joined.length <= 300 ? joined : '${joined.substring(0, 300)}…';
    final (methodLabel, methodIcon) = switch (ch.method) {
      ExtractMethod.ai => ('AI-assisted', Icons.auto_awesome),
      ExtractMethod.siteRecipe => ('Saved recipe', Icons.bookmark_added),
      ExtractMethod.heuristic => ('Offline guess', Icons.rule),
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
              Chip(label: Text('$words words')),
              Chip(
                avatar: Icon(nextFound ? Icons.check : Icons.close, size: 18),
                label: Text(nextFound
                    ? 'Next chapter link: found'
                    : 'Next chapter link: not found'),
              ),
            ]),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                border: Border(
                  left: BorderSide(
                      color: theme.colorScheme.primary, width: 4),
                ),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(excerpt, style: theme.textTheme.bodyMedium),
            ),
            if (ch.note != null) ...[
              const SizedBox(height: 8),
              Text(ch.note!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: AppServices.instance.voice.installed ? _listen : null,
                icon: const Icon(Icons.headphones),
                label: Text(many ? 'Listen (pick a chapter)' : 'Listen'),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                if (s.ai.isAvailable(AiFeature.chapterFinding) &&
                    ch.method != ExtractMethod.ai) ...[
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: () => _find(forceAi: true),
                        child: const Text('Try another way'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: _busy != null ? null : _openBrowser,
                      icon: const Icon(Icons.public),
                      label: const Text('Open in browser'),
                    ),
                  ),
                ),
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

/// Shown when the screen was opened from a share intent (Chrome → Share).
class _SharedBanner extends StatelessWidget {
  final VoidCallback onClose;

  const _SharedBanner({required this.onClose});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Icon(Icons.share, color: scheme.onPrimaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Opened from Chrome — check the story below.',
                style: TextStyle(color: scheme.onPrimaryContainer),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss',
              icon: const Icon(Icons.close),
              onPressed: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown when the site blocks direct downloads (bot check / Cloudflare).
class _BlockedBanner extends StatelessWidget {
  final String? detail;
  final VoidCallback onOpenBrowser;

  const _BlockedBanner({this.detail, required this.onOpenBrowser});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.shield_outlined,
                    color: theme.colorScheme.onErrorContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    "This site is checking you're human.",
                    style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onErrorContainer),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Pass the check in the built-in browser, then come back here.',
              style: TextStyle(color: theme.colorScheme.onErrorContainer),
            ),
            if (detail != null) ...[
              const SizedBox(height: 4),
              Text(detail!,
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onErrorContainer)),
            ],
            const SizedBox(height: 12),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: onOpenBrowser,
                icon: const Icon(Icons.public),
                label: const Text('Open in browser'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown when the page held a whole book rather than one chapter.
class _MultiChapterNotice extends StatelessWidget {
  final int count;

  const _MultiChapterNotice({required this.count});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.list, color: scheme.onSecondaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'This page contains $count chapters. '
                'Tapping Listen opens the book so you can pick one.',
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
