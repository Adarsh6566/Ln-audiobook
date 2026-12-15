/// Groq. Fast hosted open models behind an OpenAI-looking API, but with its
/// own differences: the model list reports each model's real context window
/// and output ceiling, JSON-schema enforcement exists only on some models
/// (the rest get JSON mode), only the Llama 4 models read images and only up
/// to a 4 MB base64 payload, speech/guard models share the list, and there is
/// no web search through this route.
library;

import 'dart:convert';

import '../ai_provider.dart';
import '../ai_types.dart';
import 'chat_completions.dart';

class GroqProvider extends ChatCompletionsProvider {
  const GroqProvider();

  @override
  String get id => 'groq';
  @override
  String get name => 'Groq';
  @override
  String get keyUrl => 'https://console.groq.com/keys';
  @override
  String get keyHint => 'gsk_…';
  @override
  Uri get baseUrl => Uri.parse('https://api.groq.com/openai/v1');
  @override
  String get maxTokensField => 'max_completion_tokens';

  /// 4 MB limit applies to the base64 text, i.e. about 3 MB of image.
  @override
  int? get maxImageBytes => 3 * 1024 * 1024;

  static bool isChatModel(String id) => !RegExp(
          r'whisper|tts|orpheus|playai|guard|embed|distil-whisper|safeguard')
      .hasMatch(id);

  static AiModel describe(String id,
      {String? name, int? context, int? maxOut, bool inferred = true}) {
    final schema = RegExp(r'gpt-oss|llama-4|kimi').hasMatch(id);
    final vision = id.contains('llama-4');
    return AiModel(
      id: id,
      name: name ?? id,
      contextWindow: context,
      maxOutput: maxOut,
      inferred: inferred,
      capabilities: {
        AiCapability.text,
        AiCapability.streaming,
        AiCapability.structuredOutput,
        if (schema) AiCapability.strictSchema,
        if (vision) AiCapability.vision,
      },
    );
  }

  @override
  List<AiModel> get curatedModels => [
        describe('llama-3.3-70b-versatile',
            context: 131072, maxOut: 32768, inferred: false),
        describe('meta-llama/llama-4-scout-17b-16e-instruct',
            context: 131072, maxOut: 8192, inferred: false),
        describe('openai/gpt-oss-120b',
            context: 131072, maxOut: 65536, inferred: false),
      ];

  @override
  String defaultModelFor(AiFeature feature) => switch (feature) {
        AiFeature.pageOcr => 'meta-llama/llama-4-scout-17b-16e-instruct',
        _ => 'llama-3.3-70b-versatile',
      };

  @override
  AiModel inferModel(String modelId) => describe(modelId);

  @override
  AiError classifyError(int status, Object? body, {String? model, String? key}) {
    // 413: the request (often the image) is over this model's size limit.
    if (status == 413) {
      return AiRequestError(
          name, status, 'The request is too large for this model.');
    }
    return super.classifyError(status, body, model: model, key: key);
  }

  @override
  Future<List<AiModel>> listModels(AiTransport t, String key) async {
    final r = await t.send(this, key, 'GET', endpoint('/models'),
        headers: headers(key));
    final data = AiProvider.asMap(jsonDecode(r.body))?['data'];
    if (data is! List) throw AiMalformedResponseError(name, 'no model list');
    return [
      for (final m in data.whereType<Map>())
        if (m['id'] is String &&
            isChatModel(m['id'] as String) &&
            m['active'] != false)
          describe(m['id'] as String,
              context: (m['context_window'] as num?)?.toInt(),
              maxOut: (m['max_completion_tokens'] as num?)?.toInt()),
    ];
  }
}
