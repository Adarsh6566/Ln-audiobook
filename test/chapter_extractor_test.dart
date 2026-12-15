import 'dart:convert';
import 'dart:io';

import 'package:audiobook/ai/ai_service.dart';
import 'package:audiobook/ai/ai_config.dart';
import 'package:audiobook/ai/key_store.dart';
import 'package:audiobook/ai/registry.dart';
import 'package:audiobook/web/ai_finder.dart';
import 'package:audiobook/web/chapter_extractor.dart';
import 'package:audiobook/web/page_blocks.dart';
import 'package:audiobook/web/page_fetcher.dart';
import 'package:audiobook/web/site_recipes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

String _chapterPage(int n, List<String> story) => '''
<html><head><title>Chapter $n - Great Novel | NovelSite</title></head><body>
<div class="sidebar"><h3>Popular</h3><a href="/a">Other Novel</a></div>
<div class="main">
  <h1>Chapter $n</h1>
  <div class="chapter-content" id="chr-content">
    <p>Translated by Bob. Edited by Alice.</p>
    ${story.map((s) => '<p>$s</p>').join('\n')}
    <p>If you enjoy this story, please support me on Patreon!</p>
  </div>
  <a href="/n/great/${n + 1}">Next Chapter</a>
</div></body></html>''';

final _story12 = [
  for (var i = 0; i < 8; i++)
    'Paragraph $i of chapter twelve, where Arin crosses the long bridge in '
        'the rain and wonders whether the city will still be there tomorrow.',
];
final _story13 = [
  for (var i = 0; i < 8; i++)
    'Paragraph $i of chapter thirteen, in which Tess finally reaches the '
        'tower and finds the door already open, swinging in the cold wind.',
];

/// A fake Messages API that answers with [finding] and records requests.
MockClient _fakeClaude(Map<String, Object?> finding, List<http.Request> log,
    {int status = 200}) {
  return MockClient((request) async {
    log.add(request);
    if (status != 200) {
      return http.Response(
          jsonEncode({
            'type': 'error',
            'error': {'type': 'authentication_error', 'message': 'invalid x-api-key'},
          }),
          status);
    }
    return http.Response(
        jsonEncode({
          'id': 'msg_test',
          'type': 'message',
          'role': 'assistant',
          'model': 'claude-haiku-4-5',
          'stop_reason': 'end_turn',
          'content': [
            {'type': 'text', 'text': jsonEncode(finding)},
          ],
          'usage': {'input_tokens': 1200, 'output_tokens': 60},
        }),
        200,
        headers: {'content-type': 'application/json'});
  });
}

/// An [AiService] set up as an app with a Claude key would be, talking to
/// [client] instead of the network.
Future<AiService> _claudeService(MockClient client,
    {String key = 'sk-test-1234567890'}) async {
  final providers = builtInProviders();
  final store = AiKeyStore(
      MemoryKeyBackend({'anthropic_api_key': key}), providers);
  await store.load();
  return AiService(
      keys: store,
      config: () => const AiConfig(),
      client: client,
      retryDelay: Duration.zero);
}

void main() {
  late Directory tmp;
  late RecipeStore recipes;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('extractor_test');
    recipes = await RecipeStore.open(File(p.join(tmp.path, 'recipes.json')));
  });
  tearDown(() => tmp.delete(recursive: true));

  final url12 = Uri.parse('https://novel.test/n/great/12');
  final url13 = Uri.parse('https://novel.test/n/great/13');

  /// Block indices of the story paragraphs on a [_chapterPage].
  (int, int) storyRange(PageBlocks page) {
    final start = page.blocks.indexWhere((b) => b.text.startsWith('Paragraph 0'));
    final end = page.blocks.lastIndexWhere((b) => b.text.startsWith('Paragraph 7'));
    return (start, end);
  }

  test('AI request uses Haiku with a JSON schema and page previews', () async {
    final log = <http.Request>[];
    final page = PageBlocks.parse(_chapterPage(12, _story12), url12);
    final (start, end) = storyRange(page);
    final finder = AiChapterFinder(await _claudeService(_fakeClaude({
          'title': 'Chapter 12',
          'story_ranges': [
            {'start': end, 'end': start + 3}, // reversed on purpose
            {'start': start, 'end': start + 4}, // overlaps the one above
          ],
          'next_chapter_url': '/n/great/13',
          'previous_chapter_url': null,
        }, log)));

    final finding = await finder.find(page, null);

    final request = log.single;
    expect(request.headers['x-api-key'], 'sk-test-1234567890');
    expect(request.headers['anthropic-version'], '2023-06-01');
    final body = jsonDecode(request.body) as Map;
    expect(body['model'], 'claude-haiku-4-5');
    expect(body['output_config']['format']['type'], 'json_schema');
    final prompt = body['messages'][0]['content'] as String;
    expect(prompt, contains('[$start] p'));
    expect(prompt, contains('"Next Chapter" -> https://novel.test/n/great/13'));

    // Ranges are normalised: swapped ends fixed, overlaps merged, sorted.
    expect(finding.ranges, [(start, end)]);
    expect(finding.next.toString(), 'https://novel.test/n/great/13');
    expect(finding.previous, isNull);
  });

  test('a rejected key falls back to the heuristic with an explanation',
      () async {
    final log = <http.Request>[];
    final extractor = ChapterExtractor(recipes,
        AiChapterFinder(await _claudeService(_fakeClaude({}, log, status: 401))));

    final chapter =
        await extractor.extract(_chapterPage(12, _story12), url12);

    expect(log, hasLength(1)); // 401 is not retried
    expect(chapter.method, ExtractMethod.heuristic);
    expect(chapter.note, contains('API key was rejected'));
    expect(chapter.paragraphs, containsAll(_story12));
  });

  test('AI once per site, then the saved recipe handles later chapters',
      () async {
    final page12 = PageBlocks.parse(_chapterPage(12, _story12), url12);
    final (start, end) = storyRange(page12);
    final log = <http.Request>[];
    final extractor = ChapterExtractor(
        recipes,
        AiChapterFinder(await _claudeService(_fakeClaude({
          'title': 'Chapter 12',
          'story_ranges': [
            {'start': start, 'end': end},
          ],
          'next_chapter_url': 'https://novel.test/n/great/13',
          'previous_chapter_url': null,
        }, log))));

    final ch12 = await extractor.extract(_chapterPage(12, _story12), url12);
    expect(ch12.method, ExtractMethod.ai);
    expect(ch12.paragraphs, _story12);
    expect(recipes.forHost('novel.test')!.container, '#chr-content');

    final ch13 = await extractor.extract(_chapterPage(13, _story13), url13);
    expect(log, hasLength(1), reason: 'no second AI call');
    expect(ch13.method, ExtractMethod.siteRecipe);
    // Credits and the Patreon plea were learned as non-story and dropped.
    expect(ch13.paragraphs, _story13);
    expect(ch13.next.toString(), 'https://novel.test/n/great/14');
  });

  test('recipes survive an app restart', () async {
    final page = PageBlocks.parse(_chapterPage(12, _story12), url12);
    await recipes.save(SiteRecipe.learn(page, [storyRange(page)])!);
    final reopened = await RecipeStore.open(recipes.file);
    expect(reopened.forHost('novel.test')!.dropTexts,
        contains('translated by bob. edited by alice.'));
  });

  test('bot walls are recognised', () {
    expect(looksLikeBotWall(403, ''), isTrue);
    expect(
        looksLikeBotWall(
            200, '<html><head><title>Just a moment...</title></head>'),
        isTrue);
    expect(
        looksLikeBotWall(200,
            '<html><script src="/cdn-cgi/challenge-platform/x.js"></script><p>story</p>'),
        isFalse);
  });

  final dir = Platform.environment['WEB_FIXTURES_DIR'];
  final rr = dir == null ? null : File(p.join(dir, 'royalroad.html'));
  test('real page: a recipe learned on Royal Road reproduces the story', () {
    final page = PageBlocks.parse(rr!.readAsStringSync(),
        Uri.parse('https://www.royalroad.com/fiction/21220/x/chapter/1/y'));
    // Use the heuristic's range as if the AI had chosen it.
    final extractor = ChapterExtractor(recipes, null);
    return extractor.extract(rr.readAsStringSync(), page.url).then((ch) {
      final start = page.blocks.indexWhere((b) => b.text == ch.paragraphs.first);
      final end = page.blocks.lastIndexWhere((b) => b.text == ch.paragraphs.last);
      final recipe = SiteRecipe.learn(page, [(start, end)])!;
      // ignore: avoid_print
      print('royalroad recipe selector: ${recipe.container}');
      final blocks = recipe.apply(page)!;
      expect(blocks.map((b) => b.text).toList(), ch.paragraphs);
    });
  }, skip: rr == null || !rr.existsSync() ? 'no fixture' : false);
}
