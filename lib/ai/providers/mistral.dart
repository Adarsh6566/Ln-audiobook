/// Mistral. Chat Completions with enforced JSON schema, `max_tokens`, and a
/// model list that states per-model capabilities (`completion_chat`,
/// `vision`) and context length. Error bodies use `{message, detail}` rather
/// than `{error:{message}}`. Web search is a separate agents/conversations
/// API and is not offered here.
library;

import 'dart:convert';

import '../ai_provider.dart';
import '../ai_types.dart';
import 'chat_completions.dart';

class MistralProvider extends ChatCompletionsProvider {
  const MistralProvider();

  @override
  String get id => 'mistral';
  @override
  String get name => 'Mistral';
  @override
  String get keyUrl => 'https://console.mistral.ai/api-keys';
  @override
  String get keyHint => 'API key';
  @override
  Uri get baseUrl => Uri.parse('https://api.mistral.ai/v1');
  @override
  int? get maxImageBytes => 10 * 1024 * 1024;

  static AiModel describe(String id,
      {String? name, int? context, bool? vision, bool inferred = true}) {
    final v = vision ?? RegExp(r'pixtral|small|medium|large|ministral').hasMatch(id) &&
        !id.contains('embed') &&
        !id.contains('codestral') &&
        !id.contains('moderation');
    return AiModel(
      id: id,
      name: name ?? id,
      contextWindow: context,
      inferred: inferred,
      capabilities: {
        AiCapability.text,
        AiCapability.streaming,
        AiCapability.structuredOutput,
        AiCapability.strictSchema,
        if (v) AiCapability.vision,
      },
    );
  }

  @override
  List<AiModel> get curatedModels => [
        describe('mistral-small-latest',
            name: 'Mistral Small', vision: true, inferred: false),
        describe('mistral-medium-latest',
            name: 'Mistral Medium', vision: true, inferred: false),
        describe('mistral-large-latest',
            name: 'Mistral Large', vision: true, inferred: false),
      ];

  @override
  String defaultModelFor(AiFeature feature) => 'mistral-small-latest';

  @override
  AiModel inferModel(String modelId) => describe(modelId);

  @override
  Future<List<AiModel>> listModels(AiTransport t, String key) async {
    final r = await t.send(this, key, 'GET', endpoint('/models'),
        headers: headers(key));
    final decoded = jsonDecode(r.body);
    final data = decoded is Map ? decoded['data'] : decoded;
    if (data is! List) throw AiMalformedResponseError(name, 'no model list');
    final seen = <String>{};
    return [
      for (final m in data.whereType<Map>())
        if (m['id'] is String &&
            seen.add(m['id'] as String) &&
            (AiProvider.asMap(m['capabilities'])?['completion_chat'] ?? true) == true)
          describe(m['id'] as String,
              name: m['name'] as String?,
              context: (m['max_context_length'] as num?)?.toInt(),
              vision: AiProvider.asMap(m['capabilities'])?['vision'] as bool?,
              inferred: false),
    ];
  }
}
