/// OpenAI. Chat Completions for text, JSON schema and images (the token
/// parameter is `max_completion_tokens`; reasoning models spend part of it on
/// hidden thinking, so they get headroom), and the separate Responses API for
/// web search. The model list carries no capability data, so capabilities are
/// derived from the model id.
library;

import 'dart:convert';

import '../ai_provider.dart';
import '../ai_types.dart';
import 'chat_completions.dart';

class OpenAiProvider extends ChatCompletionsProvider {
  const OpenAiProvider();

  @override
  String get id => 'openai';
  @override
  String get name => 'OpenAI';
  @override
  String get keyUrl => 'https://platform.openai.com/api-keys';
  @override
  String get keyHint => 'sk-…';
  @override
  Uri get baseUrl => Uri.parse('https://api.openai.com/v1');
  @override
  String get maxTokensField => 'max_completion_tokens';

  /// Images go inline as base64 (20 MB request cap).
  @override
  int? get maxImageBytes => 15 * 1024 * 1024;

  static bool _is(String id, List<String> prefixes) =>
      prefixes.any(id.startsWith);

  static bool isReasoning(String id) =>
      RegExp(r'^(o\d|gpt-5)').hasMatch(id) && !id.startsWith('gpt-5-chat');

  static bool isChatModel(String id) {
    if (!RegExp(r'^(gpt-|o\d|chatgpt-)').hasMatch(id)) return false;
    return !RegExp(r'audio|realtime|transcribe|tts|image|embedding|moderation|'
            r'search|instruct|codex|diarize|whisper|computer-use|deep-research')
        .hasMatch(id);
  }

  static AiModel describe(String id, {String? name, bool inferred = true}) {
    final vision = _is(id, ['gpt-4o', 'gpt-4.1', 'gpt-4-turbo', 'gpt-5', 'o1', 'o3', 'o4']) &&
        !id.startsWith('o1-mini') &&
        !id.startsWith('o3-mini');
    final schema = _is(id, ['gpt-4o', 'gpt-4.1', 'gpt-5', 'o1', 'o3', 'o4']) &&
        !id.startsWith('o1-mini') &&
        !id.startsWith('o1-preview');
    final web = (_is(id, ['gpt-4o', 'gpt-4.1', 'gpt-5', 'o3', 'o4'])) &&
        !id.contains('nano');
    final jsonMode = schema || id.startsWith('gpt-4') || id.startsWith('gpt-3.5');
    return AiModel(
      id: id,
      name: name ?? id,
      inferred: inferred,
      capabilities: {
        AiCapability.text,
        AiCapability.streaming,
        if (jsonMode) AiCapability.structuredOutput,
        if (schema) AiCapability.strictSchema,
        if (vision) AiCapability.vision,
        if (web) AiCapability.webSearch,
      },
    );
  }

  @override
  List<AiModel> get curatedModels => [
        for (final m in ['gpt-4.1', 'gpt-4.1-mini', 'gpt-4o', 'gpt-4o-mini'])
          describe(m, inferred: false),
      ];

  @override
  String defaultModelFor(AiFeature feature) => switch (feature) {
        AiFeature.chapterFinding => 'gpt-4.1-mini',
        AiFeature.pageOcr || AiFeature.webSearch => 'gpt-4.1',
      };

  @override
  AiModel inferModel(String modelId) => describe(modelId);

  @override
  int tokenBudget(AiModel model, AiRequest r) {
    // Hidden reasoning tokens count against the limit; without headroom a
    // small budget can be spent entirely on thinking and the reply is empty.
    final wanted = isReasoning(model.id) ? r.maxTokens * 4 : r.maxTokens;
    return clampMaxTokens(model, wanted);
  }

  @override
  Map<String, Object?> extraBody(AiModel model, AiRequest r) => {
        if (r.lowEffort && isReasoning(model.id)) 'reasoning_effort': 'low',
      };

  @override
  AiError classifyError(int status, Object? body, {String? model, String? key}) {
    final e = AiProvider.asMap(AiProvider.asMap(body)?['error']);
    final code = '${e?['code'] ?? ''}';
    if (code == 'insufficient_quota') return AiInsufficientCreditsError(name);
    if (code == 'model_not_found' || (status == 403 && '${e?['message']}'.contains('model'))) {
      return AiModelUnavailableError(name, model ?? 'this model');
    }
    return super.classifyError(status, body, model: model, key: key);
  }

  @override
  Future<List<AiModel>> listModels(AiTransport t, String key) async {
    final r = await t.send(this, key, 'GET', endpoint('/models'),
        headers: headers(key));
    final data = AiProvider.asMap(jsonDecode(r.body))?['data'];
    if (data is! List) throw AiMalformedResponseError(name, 'no model list');
    final out = <AiModel>[
      for (final m in data.whereType<Map>())
        if (m['id'] is String && isChatModel(m['id'] as String))
          describe(m['id'] as String),
    ]..sort((a, b) => a.id.compareTo(b.id));
    return out;
  }

  @override
  Future<AiResponse> generate(
      AiTransport t, String key, AiModel model, AiRequest request) {
    if (request.webSearch) return _searchWithResponsesApi(t, key, model, request);
    return super.generate(t, key, model, request);
  }

  /// Web search exists only on the Responses API.
  Future<AiResponse> _searchWithResponsesApi(
      AiTransport t, String key, AiModel model, AiRequest request) async {
    requireCapabilities(model, request);
    final body = {
      'model': model.id,
      if (request.system != null) 'instructions': request.system,
      'input': [
        for (final m in request.messages) {'role': m.role, 'content': m.text},
      ],
      'tools': [
        {'type': 'web_search'},
      ],
      'max_output_tokens': tokenBudget(model, request),
      if (request.lowEffort && isReasoning(model.id))
        'reasoning': {'effort': 'low'},
    };
    final r = await t.send(this, key, 'POST', endpoint('/responses'),
        headers: headers(key),
        body: jsonEncode(body),
        timeout: request.timeout,
        retries: request.retries,
        model: model.id);
    final json = AiProvider.asMap(jsonDecode(r.body));
    final output = json?['output'];
    if (output is! List) throw AiMalformedResponseError(name, 'no output');
    final text = output
        .whereType<Map>()
        .where((o) => o['type'] == 'message')
        .expand((o) => (o['content'] as List? ?? const []).whereType<Map>())
        .where((c) => c['type'] == 'output_text')
        .map((c) => '${c['text']}')
        .join();
    final incomplete = AiProvider.asMap(json?['incomplete_details']);
    final usage = AiProvider.asMap(json?['usage']);
    return AiResponse(
      text: text,
      providerName: name,
      model: (json?['model'] as String?) ?? model.id,
      truncated: incomplete?['reason'] == 'max_output_tokens',
      inputTokens: (usage?['input_tokens'] as num?)?.toInt(),
      outputTokens: (usage?['output_tokens'] as num?)?.toInt(),
    );
  }
}
