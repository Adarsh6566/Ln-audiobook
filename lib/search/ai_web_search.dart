/// For stories the libraries don't have (niche web and light novels):
/// Claude searches the web for where the story can be read free online and
/// returns the address of its first chapter. The chapter page is then opened
/// in the normal "add link" screen, which checks that story text and a
/// "next chapter" link really come out of it before anything is saved.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'book_search.dart';

class AiWebSearch {
  static const model = 'claude-opus-5-5';
  static final _endpoint = Uri.parse('https://api.anthropic.com/v1/messages');

  final String apiKey;
  final http.Client _http;

  AiWebSearch(this.apiKey, {http.Client? client})
      : _http = client ?? http.Client();

  static const _system =
      'You help a listener find where a novel can be read for free online, '
      'so an audiobook app can read it aloud chapter by chapter. Search the '
      'web. Good places are the author\'s or translator\'s own site, '
      'platforms where authors post their work (Royal Road, Scribble Hub, '
      'Wattpad, Archive of Our Own, Tapas) and free web and light novel '
      'sites that show one chapter per page with a "next chapter" link '
      '(for example lightnovel.to). Skip sites that only offer file '
      'downloads, need payment or an account for each chapter, or are mainly '
      'full of pop-up ads. For each place, give the address of the FIRST '
      'chapter page itself (not the index or the home page) when you can find '
      'it; otherwise the story\'s chapter-list page. Give at most 5, best '
      'first. Finish your answer with only a JSON object of the form '
      '{"results":[{"title":"...","author":"...","site":"...","url":"...",'
      '"is_first_chapter":true,"note":"..."}]} with no text after it. Use '
      '{"results":[]} when nothing is found.';

  Future<List<SearchHit>> search(String query) async {
    final messages = <Map<String, Object?>>[
      {'role': 'user', 'content': 'Find where I can read "$query" online.'},
    ];
    // Web searches run in a loop on the server; a long one pauses and is
    // resumed by sending the conversation back as it stands.
    for (var round = 0; round < 3; round++) {
      final json = await _send(messages);
      final stop = json['stop_reason'];
      final content = json['content'] as List;
      if (stop == 'pause_turn') {
        messages.add({'role': 'assistant', 'content': content});
        continue;
      }
      if (stop == 'refusal') {
        throw const SearchError('The AI declined this search.');
      }
      final text = content
          .whereType<Map>()
          .where((b) => b['type'] == 'text')
          .map((b) => b['text'] as String)
          .join();
      return parseAiResults(text);
    }
    throw const SearchError('The web search took too long; try again.');
  }

  Future<Map> _send(List<Map<String, Object?>> messages) async {
    final body = jsonEncode({
      'model': model,
      'max_tokens': 16000,
      'system': _system,
      'messages': messages,
      'tools': [
        {'type': 'web_search_20260209', 'name': 'web_search', 'max_uses': 6},
      ],
      'output_config': {'effort': 'low'},
      'fallbacks': 'default',
    });
    final http.Response r;
    try {
      r = await _http
          .post(_endpoint,
              headers: {
                'content-type': 'application/json',
                'x-api-key': apiKey,
                'anthropic-version': '2023-06-01',
                'anthropic-beta': 'server-side-fallback-2026-07-01',
              },
              body: body)
          .timeout(const Duration(seconds: 180));
    } on Exception catch (e) {
      throw SearchError('Could not reach the AI service ($e).');
    }
    if (r.statusCode != 200) {
      throw SearchError(switch (r.statusCode) {
        401 => 'Your Anthropic API key was rejected. Check it in Settings.',
        402 => 'Your Anthropic account is out of credits.',
        429 => 'Too many AI requests right now; try again in a minute.',
        529 => 'The AI service is overloaded; try again shortly.',
        final c => 'AI search failed (HTTP $c).',
      });
    }
    return jsonDecode(utf8.decode(r.bodyBytes)) as Map;
  }
}

/// Reads the JSON object at the end of the AI's answer. Addresses that
/// aren't plain web links are dropped.
List<SearchHit> parseAiResults(String text) {
  final start = text.lastIndexOf('{"results"');
  final from = start >= 0 ? start : text.indexOf('{');
  final to = text.lastIndexOf('}');
  if (from < 0 || to <= from) return const [];
  final Map json;
  try {
    json = jsonDecode(text.substring(from, to + 1)) as Map;
  } on FormatException {
    return const [];
  }
  final hits = <SearchHit>[];
  for (final r in (json['results'] as List? ?? const []).whereType<Map>()) {
    final url = Uri.tryParse(r['url'] as String? ?? '');
    final title = (r['title'] as String? ?? '').trim();
    if (url == null || !url.isScheme('https') && !url.isScheme('http')) {
      continue;
    }
    if (url.host.isEmpty || title.isEmpty) continue;
    final site = (r['site'] as String? ?? '').trim();
    final author = (r['author'] as String? ?? '').trim();
    final note = (r['note'] as String? ?? '').trim();
    hits.add(SearchHit(
      title: title,
      author: author.isEmpty ? null : author,
      source: site.isEmpty ? url.host.replaceFirst('www.', '') : site,
      note: note.isEmpty ? null : note,
      firstChapter: () async => url,
      needsReview: true,
    ));
  }
  return hits;
}
