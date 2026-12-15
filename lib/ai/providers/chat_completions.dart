/// Transport mechanics shared by the "chat completions" style providers
/// (OpenAI, DeepSeek, OpenRouter, Groq, Mistral). Only the mechanics are
/// shared: every hook below is where those providers genuinely differ, and
/// each adapter overrides what its API does differently (auth headers, the
/// token-limit parameter, how JSON output is requested, image limits, error
/// codes, model-list shape). Do not assume they are interchangeable.
library;

import 'dart:convert';

import '../ai_provider.dart';
import '../ai_types.dart';

abstract class ChatCompletionsProvider extends AiProvider {
  const ChatCompletionsProvider();

  /// e.g. `https://api.openai.com/v1`
  Uri get baseUrl;

  Map<String, String> headers(String key) => {'authorization': 'Bearer $key'};

  /// `max_tokens` or `max_completion_tokens`.
  String get maxTokensField => 'max_tokens';

  @override
  bool get supportsStreaming => true;

  /// How this model is asked for JSON, if at all.
  JsonStyle jsonStyle(AiModel model) => model.capabilities
          .contains(AiCapability.strictSchema)
      ? JsonStyle.schema
      : model.capabilities.contains(AiCapability.structuredOutput)
          ? JsonStyle.jsonMode
          : JsonStyle.none;

  /// Extra top-level body fields for a request (routing options etc.).
  Map<String, Object?> extraBody(AiModel model, AiRequest r) => const {};

  /// Token budget actually sent (reasoning models need headroom).
  int tokenBudget(AiModel model, AiRequest r) =>
      clampMaxTokens(model, r.maxTokens);

  Map<String, Object?> buildBody(AiModel model, AiRequest r,
      {bool stream = false}) {
    final style = r.jsonSchema == null ? JsonStyle.none : jsonStyle(model);
    if (r.jsonSchema != null && style == JsonStyle.none) {
      throw AiUnsupportedError(
          name, '${model.name} on $name cannot be asked for JSON replies.');
    }
    var system = r.system;
    if (style == JsonStyle.jsonMode) {
      system = '${system ?? ''}\n\n${jsonModeInstruction(r.jsonSchema!)}'.trim();
    }
    return {
      'model': model.id,
      'messages': [
        if (system != null) {'role': 'system', 'content': system},
        for (final m in r.messages) messageJson(m),
      ],
      maxTokensField: tokenBudget(model, r),
      if (stream) 'stream': true,
      if (style == JsonStyle.schema)
        'response_format': {
          'type': 'json_schema',
          'json_schema': {
            'name': r.schemaName,
            'strict': true,
            'schema': r.jsonSchema,
          },
        },
      if (style == JsonStyle.jsonMode)
        'response_format': {'type': 'json_object'},
      ...extraBody(model, r),
    };
  }

  Map<String, Object?> messageJson(AiMessage m) => {
        'role': m.role,
        'content': m.images.isEmpty
            ? m.text
            : [
                {'type': 'text', 'text': m.text},
                for (final img in m.images)
                  {
                    'type': 'image_url',
                    'image_url': {
                      'url': 'data:${img.mimeType};base64,${img.base64}',
                    },
                  },
              ],
      };

  Uri endpoint(String path) =>
      baseUrl.replace(path: '${baseUrl.path}$path');

  @override
  Future<AiResponse> generate(
      AiTransport t, String key, AiModel model, AiRequest request) async {
    requireCapabilities(model, request);
    final r = await t.send(
      this,
      key,
      'POST',
      endpoint('/chat/completions'),
      headers: headers(key),
      body: jsonEncode(buildBody(model, request)),
      timeout: request.timeout,
      retries: request.retries,
      model: model.id,
    );
    return parseCompletion(model, r.body, key);
  }

  AiResponse parseCompletion(AiModel model, String raw, String key) {
    final json = AiProvider.asMap(_decode(raw));
    if (json == null) throw AiMalformedResponseError(name, 'not JSON');
    // Some gateways report failures inside a 200 body.
    if (json['error'] != null) {
      final e = json['error'];
      final code = e is Map ? (e['code'] as num?)?.toInt() : null;
      throw classifyError(code ?? 500, json, model: model.id, key: key);
    }
    final choices = json['choices'];
    if (choices is! List || choices.isEmpty || choices.first is! Map) {
      throw AiMalformedResponseError(name, 'no choices');
    }
    final choice = choices.first as Map;
    final message = AiProvider.asMap(choice['message']);
    if (message == null) throw AiMalformedResponseError(name, 'no message');
    if (message['refusal'] is String && (message['refusal'] as String).isNotEmpty) {
      throw AiRefusedError(name);
    }
    final finish = choice['finish_reason'];
    if (finish == 'content_filter') throw AiRefusedError(name);
    final content = message['content'];
    final text = content is String
        ? content
        : content is List
            ? content
                .whereType<Map>()
                .map((p) => '${p['text'] ?? ''}')
                .join()
            : '';
    final usage = AiProvider.asMap(json['usage']);
    return AiResponse(
      text: text,
      providerName: name,
      model: (json['model'] as String?) ?? model.id,
      truncated: finish == 'length',
      inputTokens: (usage?['prompt_tokens'] as num?)?.toInt(),
      outputTokens: (usage?['completion_tokens'] as num?)?.toInt(),
    );
  }

  @override
  Stream<String> stream(
      AiTransport t, String key, AiModel model, AiRequest request) async* {
    requireCapabilities(model, request);
    await for (final data in t.sendStream(
      this,
      key,
      endpoint('/chat/completions'),
      headers: headers(key),
      body: jsonEncode(buildBody(model, request, stream: true)),
      timeout: request.timeout,
      model: model.id,
    )) {
      if (data == '[DONE]') break;
      final json = AiProvider.asMap(_decode(data));
      if (json == null) continue;
      if (json['error'] != null) {
        throw classifyError(500, json, model: model.id, key: key);
      }
      final choices = json['choices'];
      if (choices is! List || choices.isEmpty || choices.first is! Map) continue;
      final delta = AiProvider.asMap((choices.first as Map)['delta']);
      final piece = delta?['content'];
      if (piece is String && piece.isNotEmpty) yield piece;
    }
  }

  static Object? _decode(String s) {
    try {
      return jsonDecode(s);
    } on FormatException {
      return null;
    }
  }
}

enum JsonStyle {
  /// The API enforces the schema.
  schema,

  /// Valid JSON is enforced; the schema goes in the prompt.
  jsonMode,
  none,
}
