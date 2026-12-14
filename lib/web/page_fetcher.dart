/// Downloads a page's HTML the cheap way (plain HTTP). Sites behind bot
/// protection refuse this; [SiteBlockedError] tells the caller to fall back
/// to the in-app browser, which runs a real browser engine.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

class FetchedPage {
  final Uri url;
  final String html;

  const FetchedPage(this.url, this.html);
}

/// A page download: plain HTTP, or (for sites that refuse it) a real browser
/// engine (see `BrowserFetcher`).
typedef PageFetch = Future<FetchedPage> Function(Uri url);

class SiteBlockedError implements Exception {
  final Uri url;
  final int status;

  const SiteBlockedError(this.url, this.status);

  @override
  String toString() =>
      '${url.host} blocks direct downloads (HTTP $status). '
      'Open it in the built-in browser instead.';
}

class FetchError implements Exception {
  final String message;

  const FetchError(this.message);

  @override
  String toString() => message;
}

const browserUserAgent = 'Mozilla/5.0 (Linux; Android 14; Pixel 8) '
    'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/129.0.0.0 Mobile Safari/537.36';

class PageFetcher {
  final http.Client _http;

  PageFetcher({http.Client? client}) : _http = client ?? http.Client();

  Future<FetchedPage> fetch(Uri url) async {
    final request = http.Request('GET', url)
      ..headers.addAll({
        'User-Agent': browserUserAgent,
        'Accept': 'text/html,application/xhtml+xml',
        'Accept-Language': 'en-US,en;q=0.9',
      });
    final http.StreamedResponse streamed;
    final http.Response response;
    try {
      streamed = await _http.send(request).timeout(const Duration(seconds: 30));
      // The body too: a connection that stalls halfway (the phone cutting
      // network with the screen off) would otherwise wait forever.
      response = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 60));
    } on Exception catch (e) {
      throw FetchError('Could not reach ${url.host} ($e).');
    }
    final html = _decode(response);
    final finalUrl = streamed.request?.url ?? url;

    if (looksLikeBotWall(response.statusCode, html)) {
      throw SiteBlockedError(url, response.statusCode);
    }
    if (response.statusCode != 200) {
      throw FetchError('${url.host} answered HTTP ${response.statusCode}.');
    }
    return FetchedPage(finalUrl, html);
  }

  String _decode(http.Response response) {
    final type = response.headers['content-type'] ?? '';
    final charset = RegExp(r'charset=([\w-]+)', caseSensitive: false)
        .firstMatch(type)
        ?.group(1)
        ?.toLowerCase();
    if (charset != null && charset != 'utf-8' && charset != 'utf8') {
      final encoding = Encoding.getByName(charset);
      if (encoding != null) return encoding.decode(response.bodyBytes);
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }
}

/// Cloudflare and friends answer with a challenge page instead of content.
bool looksLikeBotWall(int status, String html) {
  if (status == 403 || status == 503 || status == 429) return true;
  final head = html.length > 4000 ? html.substring(0, 4000) : html;
  // Not "challenge-platform": Cloudflare injects that script into ordinary,
  // successful pages too.
  return head.contains('<title>Just a moment...</title>') ||
      head.contains('cf-browser-verification') ||
      head.contains('Attention Required! | Cloudflare');
}
