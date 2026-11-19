import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../web/browser_fetcher.dart';
import '../web/page_fetcher.dart';

/// A real browser inside the app, for sites that block direct downloads.
/// Browse to a chapter (passing any "verify you are human" check), then tap
/// Use this page; the page's HTML is handed back to the caller.
class BrowserScreen extends StatefulWidget {
  final Uri? initialUrl;

  const BrowserScreen({super.key, this.initialUrl});

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  InAppWebViewController? _web;
  String _host = '';
  bool _secure = true;
  double _progress = 0;
  bool _canGoBack = false;
  bool _grabbing = false;
  String? _loadError;

  Future<void> _usePage() async {
    final web = _web;
    if (web == null) return;
    setState(() => _grabbing = true);
    try {
      final title = await web.getTitle();
      if (isChallengeTitle(title)) {
        _snack(
            'The site is still checking your browser. Finish the check first.');
        return;
      }
      final html = await web.evaluateJavascript(
          source: 'document.documentElement.outerHTML');
      final url = await web.getUrl();
      if (html is! String || url == null) {
        _snack('Could not read this page.');
        return;
      }
      if (mounted) Navigator.pop(context, FetchedPage(url, html));
    } finally {
      if (mounted) setState(() => _grabbing = false);
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  void _noteUrl(Uri? url) {
    if (url == null || !mounted) return;
    setState(() {
      _host = url.host;
      _secure = url.scheme == 'https';
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _web?.goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
          title: const Text('Browser'),
          actions: [
            IconButton(
              tooltip: 'Reload',
              icon: const Icon(Icons.refresh),
              onPressed: () {
                setState(() => _loadError = null);
                _web?.reload();
              },
            ),
          ],
          bottom: _progress < 1
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  child: LinearProgressIndicator(value: _progress),
                )
              : null,
        ),
        body: SafeArea(
          child: Column(
            children: [
              // Simple toolbar: where you are, reload-free zone, and the
              // primary action.
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _secure ? Icons.lock : Icons.lock_open,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _host.isEmpty ? 'Loading…' : _host,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: _grabbing ? null : _usePage,
                        child: const Text('Use this page'),
                      ),
                    ),
                  ],
                ),
              ),
              if (_loadError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  child: Card(
                    color: scheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(Icons.cloud_off,
                              color: scheme.onErrorContainer),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _loadError!,
                              style: TextStyle(
                                  color: scheme.onErrorContainer),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 48,
                            child: FilledButton.tonal(
                              onPressed: () {
                                setState(() => _loadError = null);
                                _web?.reload();
                              },
                              child: const Text('Retry'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: InAppWebView(
                  initialUrlRequest: URLRequest(
                      url: WebUri.uri(widget.initialUrl ??
                          Uri.parse('https://www.google.com'))),
                  initialSettings:
                      InAppWebViewSettings(javaScriptEnabled: true),
                  onWebViewCreated: (c) => _web = c,
                  onLoadStart: (_, url) {
                    if (mounted) setState(() => _loadError = null);
                    _noteUrl(url);
                  },
                  onLoadStop: (c, url) async {
                    _noteUrl(url);
                    final back = await c.canGoBack();
                    if (mounted) setState(() => _canGoBack = back);
                  },
                  onProgressChanged: (_, p) =>
                      setState(() => _progress = p / 100),
                  onReceivedError: (_, request, error) {
                    if (request.isForMainFrame == true && mounted) {
                      setState(() => _loadError =
                          'This page could not be loaded: ${error.description}. '
                          'Check your connection and try again.');
                    }
                  },
                ),
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 12),
                color: scheme.surfaceContainerLow,
                child: Text(
                  'Pass the check, then tap Use this page.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
