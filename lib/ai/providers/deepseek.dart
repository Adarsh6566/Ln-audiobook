/// DeepSeek. Chat Completions look, but: no image input, no web search, no
/// JSON-schema enforcement (only `json_object` mode, which requires the word
/// "json" in the prompt, so the schema is put there), `max_tokens` (the output
/// ceiling is small for `deepseek-chat`), and a distinct "Insufficient
/// Balance" 402.
library;

import 'dart:convert';

import '../ai_provider.dart';
import '../ai_types.dart';
import 'chat_completions.dart';

class DeepSeekProvider extends ChatCompletionsProvider {
  const DeepSeekProvider();

  @override
  String get id => 'deepseek';
  @override
  String get name => 'DeepSeek';
  @override
  String get keyUrl => 'https://platform.deepseek.com/api_keys';
  @override
  String get keyHint => 'sk-…';
  @override
  Uri get baseUrl => Uri.parse('https://api.deepseek.com');

  static AiModel describe(String id, {String? name, bool inferred = true}) {
    final reasoner = id.contains('reasoner');
    return AiModel(
      id: id,
      name: name ?? id,
      inferred: inferred,
      contextWindow: 128000,
      maxOutput: reasoner ? 64000 : 8192,
      capabilities: {
        AiCapability.text,
        AiCapability.streaming,
        // JSON mode is documented for deepseek-chat; the reasoner is not
        // claimed to have it.
        if (!reasoner) AiCapability.structuredOutput,
      },
    );
  }

  @override
  List<AiModel> get curatedModels => [
        describe('deepseek-chat', name: 'DeepSeek Chat', inferred: false),
        describe('deepseek-reasoner', name: 'DeepSeek Reasoner', inferred: false),
      ];

  @override
  String defaultModelFor(AiFeature feature) => 'deepseek-chat';

  @override
  AiModel inferModel(String modelId) => describe(modelId);

  @override
  AiError classifyError(int status, Object? body, {String? model, String? key}) {
    if (status == 402) return AiInsufficientCreditsError(name);
    // 422 = invalid parameters (not a server fault).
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
        if (m['id'] is String) describe(m['id'] as String),
    ];
  }
}
