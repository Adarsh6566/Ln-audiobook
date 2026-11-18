import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../web/browser_fetcher.dart';
import '../web/page_fetcher.dart';

/// A real browser inside the app, for sites that block direct downloads.
/// Browse to a chapter (passing any "verify you are human" check), then tap
/// Listen; the page's HTML is handed back to the caller.
class BrowserScreen extends StatefulWidget {
  final Uri? initialUrl;

  const BrowserScreen({super.key, this.initialUrl});

  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  InAppWebViewController? _web;
  String _title = '';
  double _progress = 0;
  bool _canGoBack = false;
  bool _grabbing = false;

  Future<void> _listen() async {
    final web = _web;
    if (web == null) return;
    setState(() => _grabbing = true);
    try {
      final title = await web.getTitle();
      if (isChallengeTitle(title)) {
        _snack('The site is still checking your browser. Finish the check first.');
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

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _web?.goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_title.isEmpty ? 'Browser' : _title,
              maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: 'Reload',
              icon: const Icon(Icons.refresh),
              onPressed: () => _web?.reload(),
            ),
          ],
          bottom: _progress < 1
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  child: LinearProgressIndicator(value: _progress),
                )
              : null,
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _grabbing ? null : _listen,
          icon: const Icon(Icons.headphones),
          label: const Text('Listen to this page'),
        ),
        body: InAppWebView(
          initialUrlRequest: URLRequest(
              url: WebUri.uri(widget.initialUrl ?? Uri.parse('https://www.google.com'))),
          initialSettings: InAppWebViewSettings(javaScriptEnabled: true),
          onWebViewCreated: (c) => _web = c,
          onTitleChanged: (_, title) => setState(() => _title = title ?? ''),
          onProgressChanged: (_, p) => setState(() => _progress = p / 100),
          onLoadStop: (c, _) async {
            final back = await c.canGoBack();
            if (mounted) setState(() => _canGoBack = back);
          },
        ),
      ),
    );
  }
}
