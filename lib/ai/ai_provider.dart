/// The adapter interface: everything vendor-specific lives behind this, one
/// class per provider. Shared plumbing (HTTP, retries, streaming lines, error
/// redaction) is in [AiTransport]; shared parsing helpers are here.
///
/// Providers that speak "OpenAI-style" chat completions still get their own
/// adapter: auth, token-limit parameter, JSON-mode support, vision limits,
/// error codes and model lists all differ in practice.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'ai_types.dart';

/// Sends HTTP for adapters: timeouts, one retry policy, status → typed error.
/// The key is passed per call and never stored here.
class AiTransport {
  final http.Client client;
  final Duration retryDelay;

  AiTransport(this.client, {this.retryDelay = const Duration(seconds: 2)});

  Future<http.Response> send(
    AiProvider provider,
    String key,
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    Object? body,
    Duration timeout = const Duration(seconds: 60),
    int retries = 1,
    String? model,
  }) async {
    for (var attempt = 0;; attempt++) {
      final http.Response response;
      try {
        final request = http.Request(method, url)
          ..headers.addAll({'content-type': 'application/json', ...headers});
        if (body != null) request.body = body is String ? body : jsonEncode(body);
        response = await http.Response.fromStream(
            await client.send(request).timeout(timeout));
      } on Exception catch (e) {
        if (attempt < retries) continue;
        throw AiNetworkError(
            provider.name, redactSecrets(_short('$e'), key));
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return response;
      }
      final error = provider.classifyError(
          response.statusCode, decodeLenient(response.bodyBytes), model: model,
          key: key);
      if (error.transient && attempt < retries) {
        await Future<void>.delayed(retryDelay * (1 << attempt));
        continue;
      }
      throw error;
    }
  }

  /// Server-sent events: yields each `data:` payload. No retries (a stream
  /// that has started cannot be replayed).
  Stream<String> sendStream(
    AiProvider provider,
    String key,
    Uri url, {
    Map<String, String> headers = const {},
    required Object body,
    Duration timeout = const Duration(seconds: 120),
    String? model,
  }) async* {
    final request = http.Request('POST', url)
      ..headers.addAll({'content-type': 'application/json', ...headers})
      ..body = body is String ? body : jsonEncode(body);
    final http.StreamedResponse response;
    try {
      response = await client.send(request).timeout(timeout);
    } on Exception catch (e) {
      throw AiNetworkError(provider.name, redactSecrets(_short('$e'), key));
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final bytes = await response.stream.toBytes();
      throw provider.classifyError(response.statusCode, decodeLenient(bytes),
          model: model, key: key);
    }
    try {
      await for (final line in response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())) {
        if (line.startsWith('data:')) {
          final data = line.substring(5).trim();
          if (data.isNotEmpty) yield data;
        }
      }
    } on http.ClientException catch (e) {
      throw AiNetworkError(provider.name, redactSecrets(_short('$e'), key));
    }
  }

  static String _short(String s) => s.length > 160 ? '${s.substring(0, 160)}…' : s;
}

/// Decodes a body as JSON when it is, else null (HTML error pages etc.).
Object? decodeLenient(List<int> bytes) {
  try {
    return jsonDecode(utf8.decode(bytes, allowMalformed: true));
  } on FormatException {
    return null;
  }
}

/// Best-effort human text out of the many error-body shapes
/// (`{error:{message}}`, `{error:"..."}`, `{message:"..."}`, `{detail:"..."}`).
String errorDetail(Object? body, [String? key]) {
  String? found;
  if (body is Map) {
    final e = body['error'];
    if (e is Map && e['message'] is String) {
      found = e['message'] as String;
    } else if (e is String) {
      found = e;
    } else if (body['message'] is String) {
      found = body['message'] as String;
    } else if (body['detail'] is String) {
      found = body['detail'] as String;
    }
  }
  if (found == null) return '';
  found = redactSecrets(found, key);
  return found.length > 200 ? '${found.substring(0, 200)}…' : found;
}

abstract class AiProvider {
  const AiProvider();

  /// Stable id used in settings and secure-storage names.
  String get id;
  String get name;

  /// Where to get a key, shown in Settings.
  String get keyUrl;
  String get keyHint;

  /// Name of the secure-storage entry. Claude keeps the pre-multi-provider
  /// name so existing installs keep working with no migration step.
  String get storageName => 'ai_key_$id';

  /// Largest photo it accepts (raw bytes), or null when it reads no images.
  int? get maxImageBytes => null;

  /// Models the app ships, used until (and unless) the live list loads.
  List<AiModel> get curatedModels;

  /// The model used for [feature] when the user has not chosen one.
  String defaultModelFor(AiFeature feature);

  /// Capabilities for a model id the provider's list did not describe (a
  /// typed-in custom id). Heuristic, flagged `inferred`.
  AiModel inferModel(String modelId);

  Future<List<AiModel>> listModels(AiTransport t, String key);

  /// Cheap check that the key is accepted (no tokens spent).
  Future<void> verifyKey(AiTransport t, String key) async {
    await listModels(t, key);
  }

  Future<AiResponse> generate(
      AiTransport t, String key, AiModel model, AiRequest request);

  /// Text deltas as they arrive. Only for providers whose models stream.
  Stream<String> stream(
          AiTransport t, String key, AiModel model, AiRequest request) =>
      throw AiUnsupportedError(name, '$name streaming is not supported here.');

  bool get supportsStreaming => false;

  /// Maps an error status/body to a typed error. Adapters override the parts
  /// where their provider differs.
  AiError classifyError(int status, Object? body, {String? model, String? key}) {
    final detail = errorDetail(body, key);
    final lower = detail.toLowerCase();
    return switch (status) {
      401 => AiInvalidKeyError(name),
      402 => AiInsufficientCreditsError(name),
      403 => AiInvalidKeyError(name),
      404 => AiModelUnavailableError(name, model ?? 'unknown'),
      408 || 409 || 500 || 502 || 503 || 504 || 529 =>
        AiServiceUnavailableError(name),
      429 => lower.contains('quota') || lower.contains('credit') || lower.contains('billing')
          ? AiInsufficientCreditsError(name)
          : AiRateLimitError(name),
      _ => status >= 500
          ? AiServiceUnavailableError(name)
          : AiRequestError(name, status, detail),
    };
  }

  /// Fails clearly when a request asks for something this model cannot do.
  void requireCapabilities(AiModel model, AiRequest r) {
    if (r.hasImages && !model.capabilities.contains(AiCapability.vision)) {
      throw AiUnsupportedError(
          name, '${model.name} on $name cannot read images.');
    }
    if (r.webSearch && !model.capabilities.contains(AiCapability.webSearch)) {
      throw AiUnsupportedError(
          name, '${model.name} on $name has no web search.');
    }
  }

  /// Keeps a request inside what the model can write.
  int clampMaxTokens(AiModel model, int wanted) {
    final cap = model.maxOutput;
    return cap != null && wanted > cap ? cap : wanted;
  }

  /// JSON-mode prompt text for providers that cannot enforce a schema.
  String jsonModeInstruction(Map<String, Object?> schema) =>
      'Reply with only a single JSON object (no Markdown, no commentary) '
      'that follows this JSON Schema:\n${jsonEncode(schema)}';

  static Map<String, Object?>? asMap(Object? v) =>
      v is Map ? v.cast<String, Object?>() : null;
}
