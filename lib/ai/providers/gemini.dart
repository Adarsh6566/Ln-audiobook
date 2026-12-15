/// Google Gemini (Generative Language API). Nothing like the others: the key
/// travels in `x-goog-api-key`, the model is in the URL path, roles are
/// `user`/`model`, system text is `systemInstruction`, images are
/// `inlineData`, JSON output is `generationConfig.responseJsonSchema`, search
/// is the `google_search` tool, and the model list reports token limits and
/// supported methods. Thinking models spend output tokens on thinking, so
/// small budgets get headroom. Errors use gRPC-style statuses.
library;

import 'dart:convert';

import '../ai_provider.dart';
import '../ai_types.dart';

class GeminiProvider extends AiProvider {
  const GeminiProvider();

  static final _base = Uri.parse('https://generativelanguage.googleapis.com/v1beta');

  @override
  String get id => 'gemini';
  @override
  String get name => 'Google Gemini';
  @override
  String get keyUrl => 'https://aistudio.google.com/apikey';
  @override
  String get keyHint => 'AIza…';

  /// Inline image data counts against a ~20 MB request limit.
  @override
  int? get maxImageBytes => 12 * 1024 * 1024;

  @override
  bool get supportsStreaming => true;

  static const _caps = {
    AiCapability.text,
    AiCapability.structuredOutput,
    AiCapability.strictSchema,
    AiCapability.vision,
    AiCapability.webSearch,
    AiCapability.streaming,
  };

  static AiModel describe(String id,
      {String? name, int? context, int? maxOut, bool inferred = true}) {
    final bare = id.replaceFirst('models/', '');
    final textOnly = RegExp(r'embedding|aqa|imagen|veo|tts|gemma').hasMatch(bare);
    return AiModel(
      id: bare,
      name: name ?? bare,
      contextWindow: context,
      maxOutput: maxOut,
      inferred: inferred,
      capabilities: textOnly
          ? const {AiCapability.text, AiCapability.streaming}
          : _caps,
    );
  }

  @override
  List<AiModel> get curatedModels => [
        describe('gemini-2.5-flash', name: 'Gemini 2.5 Flash', inferred: false),
        describe('gemini-2.5-pro', name: 'Gemini 2.5 Pro', inferred: false),
        describe('gemini-2.5-flash-lite',
            name: 'Gemini 2.5 Flash-Lite', inferred: false),
      ];

  @override
  String defaultModelFor(AiFeature feature) => switch (feature) {
        AiFeature.chapterFinding => 'gemini-2.5-flash',
        AiFeature.pageOcr || AiFeature.webSearch => 'gemini-2.5-flash',
      };

  @override
  AiModel inferModel(String modelId) => describe(modelId);

  Map<String, String> _headers(String key) => {'x-goog-api-key': key};

  Uri _modelUrl(String model, String method, {Map<String, String>? query}) =>
      _base.replace(
          path: '${_base.path}/models/$model:$method', queryParameters: query);

  @override
  AiError classifyError(int status, Object? body, {String? model, String? key}) {
    final e = AiProvider.asMap(AiProvider.asMap(body)?['error']);
    final message = '${e?['message'] ?? ''}'.toLowerCase();
    final state = '${e?['status'] ?? ''}';
    // An unknown or malformed key is a 400, not a 401.
    if (message.contains('api key not valid') ||
        message.contains('api_key_invalid') ||
        message.contains('api key expired')) {
      return AiInvalidKeyError(name);
    }
    if (status == 403 || state == 'PERMISSION_DENIED') {
      return AiInvalidKeyError(name);
    }
    if (status == 404 || state == 'NOT_FOUND') {
      return AiModelUnavailableError(name, model ?? 'this model');
    }
    if (status == 429 || state == 'RESOURCE_EXHAUSTED') {
      return message.contains('billing') || message.contains('prepayment')
          ? AiInsufficientCreditsError(name)
          : AiRateLimitError(name);
    }
    if (state == 'UNAVAILABLE' || state == 'DEADLINE_EXCEEDED') {
      return AiServiceUnavailableError(name);
    }
    return super.classifyError(status, body, model: model, key: key);
  }

  @override
  Future<List<AiModel>> listModels(AiTransport t, String key) async {
    final out = <AiModel>[];
    String? token;
    for (var page = 0; page < 5; page++) {
      final r = await t.send(
          this,
          key,
          'GET',
          _base.replace(
              path: '${_base.path}/models',
              queryParameters: {'pageSize': '100', 'pageToken': ?token}),
          headers: _headers(key));
      final json = AiProvider.asMap(jsonDecode(r.body));
      final models = json?['models'];
      if (models is! List) throw AiMalformedResponseError(name, 'no model list');
      for (final m in models.whereType<Map>()) {
        final id = m['name'];
        final methods = (m['supportedGenerationMethods'] as List? ?? const []);
        if (id is! String || !methods.contains('generateContent')) continue;
        out.add(describe(id,
            name: m['displayName'] as String?,
            context: (m['inputTokenLimit'] as num?)?.toInt(),
            maxOut: (m['outputTokenLimit'] as num?)?.toInt(),
            inferred: false));
      }
      token = json?['nextPageToken'] as String?;
      if (token == null || token.isEmpty) break;
    }
    return out;
  }

  Map<String, Object?> _body(AiModel model, AiRequest r) {
    // Thinking models count their thinking against maxOutputTokens.
    final thinking = RegExp(r'gemini-(2\.5|3)').hasMatch(model.id);
    final budget = clampMaxTokens(
        model, thinking ? (r.maxTokens * 4).clamp(4096, 65536) : r.maxTokens);
    return {
      if (r.system != null)
        'systemInstruction': {
          'parts': [
            {'text': r.system},
          ],
        },
      'contents': [
        for (final m in r.messages)
          {
            'role': m.role == 'assistant' ? 'model' : 'user',
            'parts': [
              for (final img in m.images)
                {
                  'inlineData': {'mimeType': img.mimeType, 'data': img.base64},
                },
              {'text': m.text},
            ],
          },
      ],
      'generationConfig': {
        'maxOutputTokens': budget,
        if (r.jsonSchema != null) ...{
          'responseMimeType': 'application/json',
          'responseJsonSchema': r.jsonSchema,
        },
      },
      if (r.webSearch)
        'tools': [
          {'google_search': <String, Object?>{}},
        ],
    };
  }

  @override
  Future<AiResponse> generate(
      AiTransport t, String key, AiModel model, AiRequest request) async {
    requireCapabilities(model, request);
    if (request.jsonSchema != null && request.webSearch) {
      // The API does not allow tools together with JSON output.
      throw AiUnsupportedError(
          name, 'Gemini cannot search the web and return JSON in one request.');
    }
    final r = await t.send(this, key, 'POST', _modelUrl(model.id, 'generateContent'),
        headers: _headers(key),
        body: jsonEncode(_body(model, request)),
        timeout: request.timeout,
        retries: request.retries,
        model: model.id);
    final json = AiProvider.asMap(jsonDecode(r.body));
    return _parse(json, model);
  }

  AiResponse _parse(Map<String, Object?>? json, AiModel model) {
    if (json == null) throw AiMalformedResponseError(name, 'not JSON');
    final blocked = AiProvider.asMap(json['promptFeedback'])?['blockReason'];
    final candidates = json['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      if (blocked != null) throw AiRefusedError(name);
      throw AiMalformedResponseError(name, 'no candidates');
    }
    final c = candidates.first as Map;
    final finish = '${c['finishReason'] ?? ''}';
    if (const {'SAFETY', 'PROHIBITED_CONTENT', 'BLOCKLIST', 'SPII', 'RECITATION'}
        .contains(finish)) {
      throw AiRefusedError(name);
    }
    final parts = AiProvider.asMap(c['content'])?['parts'];
    final text = parts is List
        ? parts
            .whereType<Map>()
            .where((p) => p['thought'] != true && p['text'] is String)
            .map((p) => p['text'] as String)
            .join()
        : '';
    final usage = AiProvider.asMap(json['usageMetadata']);
    return AiResponse(
      text: text,
      providerName: name,
      model: (json['modelVersion'] as String?) ?? model.id,
      truncated: finish == 'MAX_TOKENS',
      inputTokens: (usage?['promptTokenCount'] as num?)?.toInt(),
      outputTokens: (usage?['candidatesTokenCount'] as num?)?.toInt(),
    );
  }

  @override
  Stream<String> stream(
      AiTransport t, String key, AiModel model, AiRequest request) async* {
    requireCapabilities(model, request);
    await for (final data in t.sendStream(
      this,
      key,
      _modelUrl(model.id, 'streamGenerateContent', query: {'alt': 'sse'}),
      headers: _headers(key),
      body: jsonEncode(_body(model, request)),
      timeout: request.timeout,
      model: model.id,
    )) {
      Object? json;
      try {
        json = jsonDecode(data);
      } on FormatException {
        continue;
      }
      final m = AiProvider.asMap(json);
      final candidates = m?['candidates'];
      if (candidates is! List || candidates.isEmpty) continue;
      final parts = AiProvider.asMap((candidates.first as Map)['content'])?['parts'];
      if (parts is! List) continue;
      for (final p in parts.whereType<Map>()) {
        if (p['thought'] != true && p['text'] is String) yield p['text'] as String;
      }
    }
  }
}
