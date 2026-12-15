/// The non-secret AI choices, saved in settings.json under `ai`. Keys are
/// never part of this: see key_store.dart. Absent or unreadable = defaults =
/// Claude active with each feature's own default model, which is how the app
/// behaved before providers were selectable.
library;

import 'ai_types.dart';
import 'registry.dart';

class AiChoice {
  final String provider;
  final String model;
  const AiChoice(this.provider, this.model);

  @override
  bool operator ==(Object other) =>
      other is AiChoice && other.provider == provider && other.model == model;
  @override
  int get hashCode => Object.hash(provider, model);
}

class AiConfig {
  /// Provider used by every feature without an override.
  final String activeProvider;

  /// Model chosen per provider. Missing = "automatic": the provider's own
  /// default for the feature being run.
  final Map<String, String> models;

  /// Per-feature override of provider + model.
  final Map<AiFeature, AiChoice> overrides;

  const AiConfig({
    this.activeProvider = defaultProviderId,
    this.models = const {},
    this.overrides = const {},
  });

  AiConfig copyWith({
    String? activeProvider,
    Map<String, String>? models,
    Map<AiFeature, AiChoice>? overrides,
  }) =>
      AiConfig(
        activeProvider: activeProvider ?? this.activeProvider,
        models: models ?? this.models,
        overrides: overrides ?? this.overrides,
      );

  AiConfig withModel(String provider, String? model) {
    final next = {...models};
    if (model == null || model.trim().isEmpty) {
      next.remove(provider);
    } else {
      next[provider] = model.trim();
    }
    return copyWith(models: next);
  }

  AiConfig withOverride(AiFeature feature, AiChoice? choice) {
    final next = {...overrides};
    if (choice == null) {
      next.remove(feature);
    } else {
      next[feature] = choice;
    }
    return copyWith(overrides: next);
  }

  /// Forgets everything that points at [provider] (its key was removed).
  AiConfig withoutProvider(String provider) => AiConfig(
        activeProvider:
            activeProvider == provider ? defaultProviderId : activeProvider,
        models: {...models}..remove(provider),
        overrides: {
          for (final e in overrides.entries)
            if (e.value.provider != provider) e.key: e.value,
        },
      );

  Map<String, Object?> toJson() => {
        'active': activeProvider,
        'models': models,
        'features': {
          for (final e in overrides.entries)
            e.key.name: {'provider': e.value.provider, 'model': e.value.model},
        },
      };

  /// Lenient: a missing, partial or newer-than-known value falls back to the
  /// default for that part. Unknown providers and features are dropped.
  factory AiConfig.fromJson(Object? json, {required Set<String> knownProviders}) {
    if (json is! Map) return const AiConfig();
    final active = json['active'];
    final models = <String, String>{};
    if (json['models'] is Map) {
      for (final e in (json['models'] as Map).entries) {
        if (e.key is String &&
            e.value is String &&
            knownProviders.contains(e.key) &&
            (e.value as String).isNotEmpty) {
          models[e.key as String] = e.value as String;
        }
      }
    }
    final overrides = <AiFeature, AiChoice>{};
    if (json['features'] is Map) {
      for (final e in (json['features'] as Map).entries) {
        final feature = AiFeature.byName(e.key as String?);
        final v = e.value;
        if (feature != null &&
            v is Map &&
            v['provider'] is String &&
            v['model'] is String &&
            knownProviders.contains(v['provider']) &&
            (v['model'] as String).isNotEmpty) {
          overrides[feature] = AiChoice(v['provider'] as String, v['model'] as String);
        }
      }
    }
    return AiConfig(
      activeProvider: active is String && knownProviders.contains(active)
          ? active
          : defaultProviderId,
      models: models,
      overrides: overrides,
    );
  }
}
