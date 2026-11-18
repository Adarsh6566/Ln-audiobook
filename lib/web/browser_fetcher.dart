/// Loads a page in an invisible real browser (Android WebView) and returns
/// the HTML after scripts and bot checks have run. It shares cookies with
/// the visible in-app browser, so once you've passed a site's "verify you are
/// human" check there, later chapters load here without asking again.
library;

import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'page_fetcher.dart';

const _outerHtml = 'document.documentElement.outerHTML';

/// True while the page is a bot-check interstitial rather than content.
bool isChallengeTitle(String? title) {
  final t = (title ?? '').toLowerCase();
  return t.contains('just a moment') ||
      t.contains('attention required') ||
      t.contains('checking your browser') ||
      t.contains('please wait');
}

Future<FetchedPage> fetchWithBrowser(Uri url,
    {Duration timeout = const Duration(seconds: 40)}) async {
  final done = Completer<FetchedPage>();
  var checking = false;

  Future<void> grab(InAppWebViewController controller) async {
    if (checking || done.isCompleted) return;
    checking = true;
    try {
      // A challenge page redirects to the real page by itself after a few
      // seconds; give it time before giving up.
      for (var i = 0; i < 20 && !done.isCompleted; i++) {
        final title = await controller.getTitle();
        if (!isChallengeTitle(title)) {
          final html = await controller.evaluateJavascript(source: _outerHtml);
          final current = await controller.getUrl();
          if (html is String && html.length > 500 && !done.isCompleted) {
            done.complete(FetchedPage(current ?? url, html));
          }
          return;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    } finally {
      checking = false;
    }
  }

  final view = HeadlessInAppWebView(
    initialUrlRequest: URLRequest(url: WebUri.uri(url)),
    initialSettings: InAppWebViewSettings(
      javaScriptEnabled: true,
      // Images and media don't matter for reading; skip them to save data.
      blockNetworkImage: true,
      mediaPlaybackRequiresUserGesture: true,
    ),
    onLoadStop: (controller, _) => grab(controller),
    onReceivedError: (controller, request, error) {
      if (request.isForMainFrame == true && !done.isCompleted) {
        done.completeError(
            FetchError('Could not load ${url.host}: ${error.description}'));
      }
    },
  );

  await view.run();
  try {
    return await done.future.timeout(timeout,
        onTimeout: () => throw SiteBlockedError(url, 0));
  } finally {
    await view.dispose();
  }
}
