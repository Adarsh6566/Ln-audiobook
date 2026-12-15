/// OpenRouter: one key for many vendors' models, routed by model id
/// (`vendor/model`). Differences that matter: the model list is public and
/// states each model's input modalities, context length and supported
/// parameters (so capabilities are real, not guessed), key validity is
/// checked at `/key` (the model list needs no auth), JSON output depends on
/// the model *and* the upstream host (hence `require_parameters`), web search
/// is a plugin that works with any model, 402 means out of credits, and
/// failures can arrive inside a 200 body.
library;

import 'dart:convert';

import '../ai_provider.dart';
import '../ai_types.dart';
import 'chat_completions.dart';

class OpenRouterProvider extends ChatCompletionsProvider {
  const OpenRouterProvider();

  @override
  String get id => 'openrouter';
  @override
  String get name => 'OpenRouter';
  @override
  String get keyUrl => 'https://openrouter.ai/keys';
  @override
  String get keyHint => 'sk-or-…';
  @override
  Uri get baseUrl => Uri.parse('https://openrouter.ai/api/v1');

  /// Upstream limits vary by model; stay under the strictest common one.
  @override
  int? get maxImageBytes => 15 * 1024 * 1024;

  @override
  Map<String, String> headers(String key) =>
      {...super.headers(key), 'x-title': 'LN Audiobook'};

  static AiModel describe(String id,
      {String? name,
      int? context,
      int? maxOut,
      bool vision = false,
      bool schema = false,
      bool jsonMode = false,
      bool inferred = false}) {
    return AiModel(
      id: id,
      name: name ?? id,
      contextWindow: context,
      maxOutput: maxOut,
      inferred: inferred,
      capabilities: {
        AiCapability.text,
        AiCapability.streaming,
        // The web plugin works with any model.
        AiCapability.webSearch,
        if (schema || jsonMode) AiCapability.structuredOutput,
        if (schema) AiCapability.strictSchema,
        if (vision) AiCapability.vision,
      },
    );
  }

  @override
  List<AiModel> get curatedModels => [
        describe('openai/gpt-4.1-mini',
            name: 'OpenAI GPT-4.1 mini', vision: true, schema: true),
        describe('google/gemini-2.5-flash',
            name: 'Google Gemini 2.5 Flash', vision: true, schema: true),
        describe('anthropic/claude-sonnet-5-5',
            name: 'Anthropic Claude Sonnet 5.5', vision: true, schema: true),
      ];

  @override
  String defaultModelFor(AiFeature feature) => 'openai/gpt-4.1-mini';

  /// A typed-in id: image support and JSON output are unknown, so only text
  /// and web search are claimed until the live list says otherwise.
  @override
  AiModel inferModel(String modelId) =>
      describe(modelId, inferred: true, jsonMode: true);

  @override
  Map<String, Object?> extraBody(AiModel model, AiRequest r) => {
        if (r.jsonSchema != null)
          // Only route to upstream hosts that honour response_format.
          'provider': {'require_parameters': true},
        if (r.webSearch)
          'plugins': [
            {'id': 'web', 'max_results': 5},
          ],
      };

  @override
  AiError classifyError(int status, Object? body, {String? model, String? key}) {
    if (status == 402) return AiInsufficientCreditsError(name);
    // OpenRouter answers 404 with "No endpoints found" when a model id is
    // unknown or has no host that fits the request.
    if (status == 404 || status == 400 && errorDetail(body).toLowerCase().contains('not a valid model')) {
      return AiModelUnavailableError(name, model ?? 'this model');
    }
    if (status == 403) {
      // Moderation block or key restriction.
      return AiRequestError(name, status, errorDetail(body, key));
    }
    return super.classifyError(status, body, model: model, key: key);
  }

  @override
  Future<void> verifyKey(AiTransport t, String key) async {
    await t.send(this, key, 'GET', endpoint('/key'), headers: headers(key));
  }

  @override
  Future<List<AiModel>> listModels(AiTransport t, String key) async {
    final r = await t.send(this, key, 'GET', endpoint('/models'),
        headers: headers(key));
    final data = AiProvider.asMap(jsonDecode(r.body))?['data'];
    if (data is! List) throw AiMalformedResponseError(name, 'no model list');
    final out = <AiModel>[];
    for (final m in data.whereType<Map>()) {
      final id = m['id'];
      if (id is! String) continue;
      final arch = AiProvider.asMap(m['architecture']);
      final inputs = (arch?['input_modalities'] as List? ?? const []).cast<Object?>();
      final outputs = (arch?['output_modalities'] as List? ?? const ['text']).cast<Object?>();
      if (!outputs.contains('text')) continue; // image/audio generators
      final params = (m['supported_parameters'] as List? ?? const []).cast<Object?>();
      out.add(describe(
        id,
        name: m['name'] as String?,
        context: (m['context_length'] as num?)?.toInt(),
        maxOut: (AiProvider.asMap(m['top_provider'])?['max_completion_tokens'] as num?)?.toInt(),
        vision: inputs.contains('image'),
        schema: params.contains('structured_outputs'),
        jsonMode: params.contains('response_format'),
      ));
    }
    return out;
  }
}
