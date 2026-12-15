/// The one door every AI feature goes through. A feature names what it is
/// (an [AiFeature]) and what it wants ([AiRequest]); this class decides which
/// provider/model serves it (per-feature override, else the active provider),
/// checks the model really has the needed capabilities, fetches the key,
/// calls the right adapter and turns every failure into a typed [AiError].
/// Provider-specific knowledge stays in the adapters.
library;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'ai_config.dart';
import 'ai_provider.dart';
import 'ai_types.dart';
import 'key_store.dart';
import 'registry.dart';

enum AiAuthState { unknown, ok, rejected, unreachable }

class AiStatus {
  final AiAuthState state;
  final String? detail;
  final DateTime at;
  AiStatus(this.state, [this.detail]) : at = DateTime.now();
}

/// Why a feature can or cannot run right now.
class AiAvailability {
  final bool ready;
  final String? reason;
  final AiChoice? choice;
  final String? providerName;
  const AiAvailability.ready(this.choice, this.providerName)
      : ready = true,
        reason = null;
  const AiAvailability.blocked(this.reason, [this.choice, this.providerName])
      : ready = false;
}

class AiService extends ChangeNotifier {
  final AiKeyStore keys;
  final AiConfig Function() _config;
  final List<AiProvider> providers;
  final AiTransport _transport;

  final Map<String, List<AiModel>> _models = {};
  final Map<String, AiStatus> _status = {};

  AiService({
    required this.keys,
    required this._config,
    http.Client? client,
    List<AiProvider>? providers,
    Duration retryDelay = const Duration(seconds: 2),
  })  : providers = providers ?? builtInProviders(),
        _transport = AiTransport(client ?? http.Client(), retryDelay: retryDelay);

  AiProvider provider(String id) => providers.firstWhere((p) => p.id == id,
      orElse: () => providers.firstWhere((p) => p.id == defaultProviderId));

  AiConfig get config => _config();

  AiStatus? statusOf(String providerId) => _status[providerId];

  void _setStatus(String id, AiAuthState s, [String? detail]) {
    _status[id] = AiStatus(s, detail);
    notifyListeners();
  }

  // ------------------------------------------------------------- resolution

  /// The provider + model [feature] would use, ignoring whether it is usable.
  AiChoice choiceFor(AiFeature feature) {
    final o = config.overrides[feature];
    if (o != null && keys.has(o.provider)) return o;
    final p = provider(config.activeProvider);
    return AiChoice(p.id, config.models[p.id] ?? p.defaultModelFor(feature));
  }

  /// A known model (live list, else shipped list), or one inferred from its id.
  AiModel modelFor(String providerId, String modelId) {
    for (final m in cachedModels(providerId)) {
      if (m.id == modelId) return m;
    }
    return provider(providerId).inferModel(modelId);
  }

  /// Why [providerId]/[modelId] cannot serve [feature], or null if it can.
  /// Used by the settings pickers to refuse a bad selection up front.
  String? validate(AiFeature feature, String providerId, String modelId) {
    final p = provider(providerId);
    final m = modelFor(providerId, modelId);
    final missing = feature.needs.where((c) => !m.capabilities.contains(c));
    if (missing.isEmpty) return null;
    final what = missing.map((c) => c.label.toLowerCase()).join(' and ');
    return '${m.name} on ${p.name} has no $what, which ${feature.label.toLowerCase()} needs.';
  }

  AiAvailability availability(AiFeature feature) {
    final choice = choiceFor(feature);
    final p = provider(choice.provider);
    if (!keys.has(p.id)) {
      return AiAvailability.blocked(
          'Add a ${p.name} key in Settings → AI Providers.', choice, p.name);
    }
    final problem = validate(feature, p.id, choice.model);
    if (problem != null) {
      return AiAvailability.blocked(problem, choice, p.name);
    }
    return AiAvailability.ready(choice, p.name);
  }

  bool isAvailable(AiFeature feature) => availability(feature).ready;

  // ------------------------------------------------------------------ models

  /// Live list if fetched, else the shipped list.
  List<AiModel> cachedModels(String providerId) =>
      _models[providerId] ?? provider(providerId).curatedModels;

  bool hasLiveModels(String providerId) => _models.containsKey(providerId);

  /// Fetches the provider's model list (needs its key). On failure the
  /// shipped list stays in use and the error is rethrown for the UI.
  Future<List<AiModel>> refreshModels(String providerId) async {
    final p = provider(providerId);
    final key = await _requireKey(p);
    try {
      final list = await _guard(p, () => p.listModels(_transport, key));
      if (list.isNotEmpty) _models[providerId] = list;
      _setStatus(providerId, AiAuthState.ok);
      return cachedModels(providerId);
    } on AiInvalidKeyError {
      _setStatus(providerId, AiAuthState.rejected);
      rethrow;
    }
  }

  /// Checks the key (no tokens spent) and, when the chosen model is known not
  /// to exist on the provider, says so.
  Future<AiStatus> testConnection(String providerId) async {
    final p = provider(providerId);
    try {
      final key = await _requireKey(p);
      await _guard(p, () => p.verifyKey(_transport, key));
      // Refresh the list too: it doubles as the model-exists check.
      try {
        final list = await _guard(p, () => p.listModels(_transport, key));
        if (list.isNotEmpty) _models[providerId] = list;
      } on AiError {
        // The key works; a model list failure is not a connection failure.
      }
      final chosen = config.models[providerId];
      if (chosen != null &&
          hasLiveModels(providerId) &&
          !cachedModels(providerId).any((m) => m.id == chosen) &&
          providerId != 'openrouter') {
        _setStatus(providerId, AiAuthState.ok,
            'Key accepted, but “$chosen” is not in ${p.name}’s model list.');
      } else {
        _setStatus(providerId, AiAuthState.ok);
      }
    } on AiInvalidKeyError {
      _setStatus(providerId, AiAuthState.rejected);
    } on AiNetworkError catch (e) {
      _setStatus(providerId, AiAuthState.unreachable, '$e');
    } on AiError catch (e) {
      _setStatus(providerId, AiAuthState.unreachable, '$e');
    }
    return _status[providerId]!;
  }

  // ----------------------------------------------------------------- calling

  Future<AiResponse> generate(AiFeature feature, AiRequest request) async {
    final (p, key, model) = await _prepare(feature, request);
    try {
      final r = await _guard(p, () => p.generate(_transport, key, model, request));
      _setStatus(p.id, AiAuthState.ok);
      if (r.truncated && request.requireComplete) throw AiTruncatedError(p.name);
      return r;
    } on AiInvalidKeyError {
      _setStatus(p.id, AiAuthState.rejected);
      rethrow;
    }
  }

  /// Text as it arrives, for providers/models that stream.
  Stream<String> stream(AiFeature feature, AiRequest request) async* {
    final (p, key, model) = await _prepare(feature, request);
    if (!p.supportsStreaming || !model.capabilities.contains(AiCapability.streaming)) {
      throw AiUnsupportedError(p.name, '${model.name} on ${p.name} cannot stream.');
    }
    try {
      yield* p.stream(_transport, key, model, request);
      _setStatus(p.id, AiAuthState.ok);
    } on AiInvalidKeyError {
      _setStatus(p.id, AiAuthState.rejected);
      rethrow;
    }
  }

  /// Largest photo the provider serving [feature] accepts (null: none).
  int? maxImageBytes(AiFeature feature) =>
      provider(choiceFor(feature).provider).maxImageBytes;

  Future<(AiProvider, String, AiModel)> _prepare(
      AiFeature feature, AiRequest request) async {
    final a = availability(feature);
    if (!a.ready) {
      throw AiNotConfiguredError(a.providerName ?? 'AI', a.reason!);
    }
    final p = provider(a.choice!.provider);
    final model = modelFor(p.id, a.choice!.model);
    final missing = request.needs.where((c) => !model.capabilities.contains(c));
    if (missing.isNotEmpty) {
      throw AiUnsupportedError(p.name,
          '${model.name} on ${p.name} lacks ${missing.map((c) => c.label.toLowerCase()).join(' and ')}.');
    }
    return (p, await _requireKey(p), model);
  }

  Future<String> _requireKey(AiProvider p) async {
    final key = await keys.read(p.id);
    if (key == null) {
      throw AiNotConfiguredError(
          p.name, 'Add a ${p.name} key in Settings → AI Providers.');
    }
    return key;
  }

  /// Unexpected parse failures become [AiMalformedResponseError], never a raw
  /// exception (whose text could carry response fragments).
  Future<T> _guard<T>(AiProvider p, Future<T> Function() body) async {
    try {
      return await body();
    } on AiError {
      rethrow;
    } on FormatException {
      throw AiMalformedResponseError(p.name);
    } on TypeError {
      throw AiMalformedResponseError(p.name);
    } on StateError {
      throw AiMalformedResponseError(p.name);
    }
  }
}
