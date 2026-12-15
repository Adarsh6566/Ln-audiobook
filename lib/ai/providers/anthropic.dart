/// Anthropic Claude: the Messages API. Its own shapes: `x-api-key` +
/// `anthropic-version` headers, `system` as a top-level field, content blocks,
/// schema via `output_config.format`, server-side `web_search` tool, and
/// `stop_reason` instead of finish reasons. The request bodies here reproduce
/// the ones the app sent before multi-provider support.
library;

import 'dart:convert';

import '../ai_provider.dart';
import '../ai_types.dart';

class AnthropicProvider extends AiProvider {
  const AnthropicProvider();

  static final _base = Uri.parse('https://api.anthropic.com/v1');
  static const _version = '2023-06-01';
  static const _fallbackBeta = 'server-side-fallback-2026-07-01';

  @override
  String get id => 'anthropic';
  @override
  String get name => 'Claude (Anthropic)';
  @override
  String get keyUrl => 'https://console.anthropic.com/settings/keys';
  @override
  String get keyHint => 'sk-ant-…';

  /// Same entry the app has always used.
  @override
  String get storageName => 'anthropic_api_key';

  /// The API refuses images over 5 MB (before base64).
  @override
  int? get maxImageBytes => 5 * 1024 * 1024;

  @override
  bool get supportsStreaming => true;

  static const _all = {
    AiCapability.text,
    AiCapability.structuredOutput,
    AiCapability.strictSchema,
    AiCapability.vision,
    AiCapability.webSearch,
    AiCapability.streaming,
  };

  @override
  List<AiModel> get curatedModels => const [
        AiModel(id: 'claude-haiku-4-5', name: 'Claude Haiku 4.5', capabilities: _all),
        AiModel(id: 'claude-sonnet-5-5', name: 'Claude Sonnet 5.5', capabilities: _all),
        AiModel(id: 'claude-opus-5-5', name: 'Claude Opus 5.5', capabilities: _all),
      ];

  /// Cheap model for page-structure picking; strongest for reading photos and
  /// searching the web (what the app used before models were selectable).
  @override
  String defaultModelFor(AiFeature feature) => switch (feature) {
        AiFeature.chapterFinding => 'claude-haiku-4-5',
        AiFeature.pageOcr || AiFeature.webSearch => 'claude-opus-5-5',
      };

  @override
  AiModel inferModel(String modelId) => AiModel(
      id: modelId,
      name: modelId,
      capabilities: modelId.startsWith('claude') ? _all : const {AiCapability.text},
      inferred: true);

  Map<String, String> _headers(String key, {bool beta = false}) => {
        'x-api-key': key,
        'anthropic-version': _version,
        if (beta) 'anthropic-beta': _fallbackBeta,
      };

  @override
  AiError classifyError(int status, Object? body, {String? model, String? key}) {
    final type = body is Map && body['error'] is Map
        ? '${(body['error'] as Map)['type']}'
        : '';
    if (status == 403) {
      // Anthropic: 403 = this key may not use the model / feature.
      return AiModelUnavailableError(name, model ?? 'this model');
    }
    if (type == 'billing_error') return AiInsufficientCreditsError(name);
    if (type == 'overloaded_error') return AiServiceUnavailableError(name);
    return super.classifyError(status, body, model: model, key: key);
  }

  @override
  Future<List<AiModel>> listModels(AiTransport t, String key) async {
    final out = <AiModel>[];
    String? after;
    for (var page = 0; page < 5; page++) {
      final url = _base.replace(
          path: '${_base.path}/models',
          queryParameters: {'limit': '100', 'after_id': ?after});
      final r = await t.send(this, key, 'GET', url, headers: _headers(key));
      final json = AiProvider.asMap(_decode(r.body));
      final data = json?['data'];
      if (data is! List) throw AiMalformedResponseError(name, 'no model list');
      for (final m in data.whereType<Map>()) {
        final id = m['id'];
        if (id is! String) continue;
        out.add(AiModel(
          id: id,
          name: (m['display_name'] as String?) ?? id,
          contextWindow: (m['max_input_tokens'] as num?)?.toInt(),
          maxOutput: (m['max_tokens'] as num?)?.toInt(),
          capabilities: _capsFrom(m),
        ));
      }
      if (json?['has_more'] == true && json?['last_id'] is String) {
        after = json!['last_id'] as String;
      } else {
        break;
      }
    }
    return out;
  }

  /// Newer list responses carry a `capabilities` object; absent that, every
  /// Claude model accepts text, images and JSON output.
  Set<AiCapability> _capsFrom(Map m) {
    final c = m['capabilities'];
    if (c is! Map) return _all;
    bool has(String k) => c[k] is Map && (c[k] as Map)['supported'] == true;
    return {
      AiCapability.text,
      AiCapability.streaming,
      AiCapability.webSearch,
      if (has('image_input') || !c.containsKey('image_input')) AiCapability.vision,
      if (has('structured_outputs') || !c.containsKey('structured_outputs')) ...{
        AiCapability.structuredOutput,
        AiCapability.strictSchema,
      },
    };
  }

  Map<String, Object?> _body(AiModel model, AiRequest r, {bool stream = false}) {
    return {
      'model': model.id,
      'max_tokens': clampMaxTokens(model, r.maxTokens),
      if (r.system != null) 'system': r.system,
      'messages': [for (final m in r.messages) _message(m)],
      if (stream) 'stream': true,
      if (r.webSearch)
        'tools': [
          {'type': 'web_search_20260209', 'name': 'web_search', 'max_uses': 6},
        ],
      if (r.jsonSchema != null || r.lowEffort)
        'output_config': {
          if (r.lowEffort) 'effort': 'low',
          if (r.jsonSchema != null)
            'format': {'type': 'json_schema', 'schema': r.jsonSchema},
        },
      // If a safety check declines, let the API retry on a fallback model
      // instead of failing the page.
      if (r.lowEffort || r.webSearch) 'fallbacks': 'default',
    };
  }

  Map<String, Object?> _message(AiMessage m) => {
        'role': m.role,
        'content': m.images.isEmpty
            ? m.text
            : [
                for (final img in m.images)
                  {
                    'type': 'image',
                    'source': {
                      'type': 'base64',
                      'media_type': img.mimeType,
                      'data': img.base64,
                    },
                  },
                {'type': 'text', 'text': m.text},
              ],
      };

  @override
  Future<AiResponse> generate(
      AiTransport t, String key, AiModel model, AiRequest request) async {
    requireCapabilities(model, request);
    final beta = request.lowEffort || request.webSearch;
    final messages = <Map<String, Object?>>[
      for (final m in request.messages) _message(m),
    ];
    // Server-side web searches pause long turns; resume by sending the
    // conversation back as it stands.
    for (var round = 0; round < 3; round++) {
      final body = _body(model, request)..['messages'] = messages;
      final r = await t.send(
        this,
        key,
        'POST',
        _base.replace(path: '${_base.path}/messages'),
        headers: _headers(key, beta: beta),
        body: jsonEncode(body),
        timeout: request.timeout,
        retries: request.retries,
        model: model.id,
      );
      final json = AiProvider.asMap(_decode(r.body));
      if (json == null || json['content'] is! List) {
        throw AiMalformedResponseError(name, 'no content');
      }
      final stop = json['stop_reason'];
      final content = json['content'] as List;
      if (stop == 'pause_turn' && round < 2) {
        messages.add({'role': 'assistant', 'content': content});
        continue;
      }
      if (stop == 'refusal') throw AiRefusedError(name);
      final text = content
          .whereType<Map>()
          .where((b) => b['type'] == 'text')
          .map((b) => '${b['text']}')
          .join();
      final usage = AiProvider.asMap(json['usage']);
      return AiResponse(
        text: text,
        providerName: name,
        model: (json['model'] as String?) ?? model.id,
        truncated: stop == 'max_tokens',
        inputTokens: (usage?['input_tokens'] as num?)?.toInt(),
        outputTokens: (usage?['output_tokens'] as num?)?.toInt(),
      );
    }
    throw AiServiceUnavailableError(name);
  }

  @override
  Stream<String> stream(
      AiTransport t, String key, AiModel model, AiRequest request) async* {
    requireCapabilities(model, request);
    await for (final data in t.sendStream(
      this,
      key,
      _base.replace(path: '${_base.path}/messages'),
      headers: _headers(key, beta: request.lowEffort || request.webSearch),
      body: jsonEncode(_body(model, request, stream: true)),
      timeout: request.timeout,
      model: model.id,
    )) {
      final json = AiProvider.asMap(_decode(data));
      if (json == null) continue;
      if (json['type'] == 'error') {
        throw classifyError(
            json['error'] is Map && (json['error'] as Map)['type'] == 'overloaded_error'
                ? 529
                : 500,
            json,
            model: model.id,
            key: key);
      }
      final delta = AiProvider.asMap(json['delta']);
      if (json['type'] == 'content_block_delta' && delta?['type'] == 'text_delta') {
        yield '${delta!['text']}';
      }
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
