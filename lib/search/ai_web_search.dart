/// For stories the libraries don't have (niche web and light novels):
/// the AI provider searches the web for where the story can be read free online and
/// returns the address of its first chapter. The chapter page is then opened
/// in the normal "add link" screen, which checks that story text and a
/// "next chapter" link really come out of it before anything is saved.
library;

import 'dart:convert';

import '../ai/ai_service.dart';
import '../ai/ai_types.dart';
import 'book_search.dart';

class AiWebSearch {
  final AiService _ai;

  AiWebSearch(this._ai);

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
    try {
      final response = await _ai.generate(
        AiFeature.webSearch,
        AiRequest(
          system: _system,
          messages: [AiMessage.user('Find where I can read "$query" online.')],
          maxTokens: 16000,
          webSearch: true,
          lowEffort: true,
          requireComplete: false, // a cut-off answer may still hold results
          timeout: const Duration(seconds: 180),
          retries: 0,
        ),
      );
      return parseAiResults(response.text);
    } on AiRefusedError {
      throw const SearchError('The AI declined this search.');
    } on AiError catch (e) {
      throw SearchError('$e');
    }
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
