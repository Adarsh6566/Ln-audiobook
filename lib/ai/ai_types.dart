/// The vocabulary shared by every AI feature and every provider adapter:
/// what a feature needs, what a model can do, the request/response shapes and
/// the typed errors. Nothing here knows about any vendor.
library;

import 'dart:convert';
import 'dart:typed_data';

/// What a model can do. Features declare what they need; adapters declare what
/// each model offers. Never claim one that is not real: a missing capability
/// disables the feature rather than being faked.
enum AiCapability {
  text('Text'),

  /// Can be told to answer with a JSON object (native schema *or* JSON mode).
  /// The app still validates every reply itself.
  structuredOutput('JSON replies'),

  /// The API itself enforces the JSON schema (not just "valid JSON").
  strictSchema('Enforced schema'),
  vision('Reads images'),
  webSearch('Web search'),
  streaming('Streaming');

  final String label;
  const AiCapability(this.label);
}

/// The app's AI-powered features. Adding one is a new value here plus a call
/// to `AiService.generate`; no provider code changes.
enum AiFeature {
  chapterFinding(
    'Chapter finding',
    'Picks the story text on a new website’s page. Sends the page’s text '
        'previews and links.',
    {AiCapability.structuredOutput},
  ),
  pageOcr(
    'Photo page reading',
    'Reads the text off photos of book pages. Sends the photo.',
    {AiCapability.vision, AiCapability.structuredOutput},
  ),
  webSearch(
    'Web search for a book',
    'Finds where a novel can be read online. Sends your search words.',
    {AiCapability.webSearch},
  );

  final String label;
  final String description;
  final Set<AiCapability> needs;
  const AiFeature(this.label, this.description, this.needs);

  static AiFeature? byName(String? name) {
    for (final f in values) {
      if (f.name == name) return f;
    }
    return null;
  }
}

class AiModel {
  final String id;
  final String name;

  /// Tokens the model reads, and the most it can write. Null when the
  /// provider does not say.
  final int? contextWindow;
  final int? maxOutput;
  final Set<AiCapability> capabilities;

  /// Capabilities were guessed from the id (a custom model or a provider
  /// whose model list carries no capability data).
  final bool inferred;

  const AiModel({
    required this.id,
    String? name,
    this.contextWindow,
    this.maxOutput,
    this.capabilities = const {AiCapability.text},
    this.inferred = false,
  }) : name = name ?? id;

  bool supports(Set<AiCapability> needs) =>
      needs.every(capabilities.contains);

  /// "128k context · reads images" for pickers.
  String get summary {
    final parts = <String>[
      if (contextWindow != null) '${_k(contextWindow!)} context',
      if (capabilities.contains(AiCapability.vision)) 'images',
      if (capabilities.contains(AiCapability.webSearch)) 'web search',
      if (!capabilities.contains(AiCapability.structuredOutput)) 'no JSON mode',
    ];
    return parts.join(' · ');
  }

  static String _k(int n) {
    if (n >= 1000000) {
      final m = (n / 1000000).toStringAsFixed(1);
      return '${m.endsWith('.0') ? m.substring(0, m.length - 2) : m}M';
    }
    return n >= 1000 ? '${(n / 1000).round()}k' : '$n';
  }
}

class AiImage {
  final Uint8List bytes;
  final String mimeType;
  const AiImage(this.bytes, this.mimeType);

  String get base64 => base64Encode(bytes);
}

class AiMessage {
  /// 'user' or 'assistant'.
  final String role;
  final String text;
  final List<AiImage> images;
  const AiMessage.user(this.text, {this.images = const []}) : role = 'user';
  const AiMessage.assistant(this.text)
      : role = 'assistant',
        images = const [];
}

/// A provider-neutral request. Adapters translate it; they may refuse what
/// they cannot do (with [AiUnsupportedError]) but never silently drop it.
class AiRequest {
  final String? system;
  final List<AiMessage> messages;

  /// A JSON schema the reply must follow. Strict providers enforce it; JSON
  /// mode providers get it in the prompt. Null means free text.
  final Map<String, Object?>? jsonSchema;
  final String schemaName;
  final int maxTokens;

  /// Let the provider search the web while answering.
  final bool webSearch;

  /// Plain copying and picking need little thinking; adapters that have a
  /// low-effort setting use it.
  final bool lowEffort;

  /// Throw [AiTruncatedError] when the reply was cut off. Off for features
  /// that can use a partial answer.
  final bool requireComplete;

  final Duration timeout;

  /// Extra attempts after a transient failure (rate limit, overload, network).
  final int retries;

  const AiRequest({
    this.system,
    required this.messages,
    this.jsonSchema,
    this.schemaName = 'reply',
    this.maxTokens = 1024,
    this.webSearch = false,
    this.lowEffort = false,
    this.requireComplete = true,
    this.timeout = const Duration(seconds: 60),
    this.retries = 1,
  });

  bool get hasImages => messages.any((m) => m.images.isNotEmpty);

  /// What a model must offer to serve this request.
  Set<AiCapability> get needs => {
        AiCapability.text,
        if (jsonSchema != null) AiCapability.structuredOutput,
        if (hasImages) AiCapability.vision,
        if (webSearch) AiCapability.webSearch,
      };
}

class AiResponse {
  final String text;
  final String providerName;
  final String model;
  final bool truncated;
  final int? inputTokens;
  final int? outputTokens;

  const AiResponse({
    required this.text,
    required this.providerName,
    required this.model,
    this.truncated = false,
    this.inputTokens,
    this.outputTokens,
  });

  /// The reply parsed as a JSON object. Tolerates a Markdown code fence or a
  /// sentence around the object (JSON mode on some providers adds them).
  Map<String, Object?> jsonObject() {
    var s = text.trim();
    final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(s);
    if (fence != null) s = fence.group(1)!.trim();
    if (!s.startsWith('{')) {
      final a = s.indexOf('{');
      final b = s.lastIndexOf('}');
      if (a >= 0 && b > a) s = s.substring(a, b + 1);
    }
    try {
      final v = jsonDecode(s);
      if (v is Map) return v.cast<String, Object?>();
    } on FormatException {
      // fall through
    }
    throw AiMalformedResponseError(providerName,
        'the reply was not the JSON object that was asked for');
  }
}

// ---------------------------------------------------------------- errors

/// Base of every AI failure. [toString] is the text shown to the user, so it
/// is plain English, names the provider and never contains a key.
abstract class AiError implements Exception {
  final String provider;
  const AiError(this.provider);

  /// Retrying later could help.
  bool get transient => false;

  String get message;

  @override
  String toString() => message;
}

class AiNotConfiguredError extends AiError {
  final String reason;
  const AiNotConfiguredError(super.provider, this.reason);
  @override
  String get message => reason;
}

class AiInvalidKeyError extends AiError {
  const AiInvalidKeyError(super.provider);
  @override
  String get message =>
      'Your $provider API key was rejected. Check it in Settings → AI Providers.';
}

class AiInsufficientCreditsError extends AiError {
  const AiInsufficientCreditsError(super.provider);
  @override
  String get message =>
      'Your $provider account is out of credits or over its spending limit.';
}

class AiRateLimitError extends AiError {
  const AiRateLimitError(super.provider);
  @override
  bool get transient => true;
  @override
  String get message =>
      'Too many requests to $provider right now; try again in a minute.';
}

/// 5xx and overload responses.
class AiServiceUnavailableError extends AiError {
  const AiServiceUnavailableError(super.provider);
  @override
  bool get transient => true;
  @override
  String get message =>
      '$provider is overloaded or down at the moment; try again shortly.';
}

class AiModelUnavailableError extends AiError {
  final String model;
  const AiModelUnavailableError(super.provider, this.model);
  @override
  String get message => 'The model “$model” is not available on $provider '
      'with this key. Pick another in Settings → AI Providers.';
}

class AiNetworkError extends AiError {
  final String detail;
  const AiNetworkError(super.provider, this.detail);
  @override
  bool get transient => true;
  @override
  String get message =>
      'Could not reach $provider ($detail). Check your internet connection.';
}

class AiMalformedResponseError extends AiError {
  final String detail;
  const AiMalformedResponseError(super.provider, [this.detail = '']);
  @override
  String get message => '$provider sent an answer the app could not read'
      '${detail.isEmpty ? '' : ' ($detail)'}.';
}

/// The provider or model cannot do what was asked.
class AiUnsupportedError extends AiError {
  final String reason;
  const AiUnsupportedError(super.provider, this.reason);
  @override
  String get message => reason;
}

/// The model declined (safety filter / refusal).
class AiRefusedError extends AiError {
  const AiRefusedError(super.provider);
  @override
  String get message => '$provider declined to answer this request.';
}

class AiTruncatedError extends AiError {
  const AiTruncatedError(super.provider);
  @override
  String get message =>
      '$provider ran out of room before finishing its answer.';
}

/// Any other non-success status.
class AiRequestError extends AiError {
  final int status;
  final String detail;
  const AiRequestError(super.provider, this.status, [this.detail = '']);
  @override
  String get message =>
      '$provider rejected the request (HTTP $status). $detail'.trim();
}

/// Scrubs anything that looks like a credential, and the key itself, out of
/// text that may reach the screen, logs or a crash report. Providers do echo
/// key fragments in their error messages.
String redactSecrets(String text, [String? key]) {
  var out = text;
  if (key != null && key.length >= 4) out = out.replaceAll(key, '[key]');
  out = out.replaceAll(
      RegExp(r'\b(?:sk|gsk|pk|rk|xai)[-_][A-Za-z0-9_\-*.]{6,}'), '[key]');
  out = out.replaceAll(RegExp(r'\bAIza[A-Za-z0-9_\-]{10,}'), '[key]');
  out = out.replaceAll(
      RegExp(r'bearer\s+[A-Za-z0-9._\-]{8,}', caseSensitive: false),
      'Bearer [key]');
  return out;
}

/// "••••1234": only the last four characters, and only for keys long enough
/// that four characters reveal little. Never the whole key.
String maskKey(String key) {
  if (key.length < 12) return '••••';
  return '••••${key.substring(key.length - 4)}';
}
