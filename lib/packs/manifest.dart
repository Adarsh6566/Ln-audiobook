/// Pack manifest (Section 10.2) and the strict-object helper every schema
/// uses. Unknown keys are always an error: a pack can only say what the
/// schema lets it say.
library;

import 'pack_error.dart';

enum PackType {
  theme('theme'),
  coverSet('cover_set'),
  textPreset('text_preset'),
  skipRules('skip_rules'),
  pronunciation('pronunciation'),
  voicePreset('voice_preset'),
  shelfPreset('shelf_preset');

  const PackType(this.wire);
  final String wire;

  static PackType? fromWire(Object? v) {
    for (final t in values) {
      if (t.wire == v) return t;
    }
    return null;
  }

  /// Packs of these types change the words that get synthesised, so they
  /// feed the audio cache identity (AGENTS rule 1 applied to packs).
  bool get affectsSpeech =>
      this == skipRules || this == pronunciation || this == voicePreset;

  /// Plain summary shown before a pack is enabled (Section 10.4).
  String get summary => switch (this) {
        theme => 'This pack changes: colours only.',
        coverSet => 'This pack changes: the cover pictures and their colours.',
        textPreset => 'This pack changes: font, text size, spacing and margins.',
        skipRules => 'This pack changes: which phrases are muted when read aloud. '
            'The text stays on screen.',
        pronunciation => 'This pack changes: how some words are pronounced.',
        voicePreset => 'This pack changes: voice, speed and pauses.',
        shelfPreset => 'This pack changes: shelf sorting, filter and layout.',
      };
}

/// The only schema version this build understands.
const int supportedSchemaVersion = 1;

final RegExp _idRe = RegExp(r'^[a-z0-9][a-z0-9._-]{2,63}$');
final RegExp _versionRe = RegExp(r'^\d{1,4}\.\d{1,4}\.\d{1,4}$');
final RegExp _hashRe = RegExp(r'^[0-9a-f]{64}$');

class PackManifest {
  PackManifest({
    required this.id,
    required this.name,
    required this.type,
    required this.version,
    required this.author,
    required this.description,
    required this.licence,
    required this.minAppVersion,
    required this.sha256,
    required this.files,
  });

  final String id;
  final String name;
  final PackType type;
  final String version;
  final String author;
  final String description;
  final String licence;
  final String minAppVersion;
  final String sha256;
  final List<String> files;

  static const _keys = {
    'id', 'name', 'type', 'version', 'schema_version', 'author',
    'description', 'licence', 'min_app_version', 'sha256', 'files',
  };

  factory PackManifest.parse(Object? json) {
    final m = strictObject(json, 'manifest', required: _keys);
    final type = PackType.fromWire(m['type']);
    if (type == null) {
      throw PackException(PackFailure.badValue, 'Unknown pack type "${m['type']}".');
    }
    final schema = m['schema_version'];
    if (schema is! int) {
      throw PackException(PackFailure.badValue, 'schema_version must be a number.');
    }
    if (schema != supportedSchemaVersion) {
      throw PackException(PackFailure.unsupported,
          'This pack uses schema version $schema; this app understands $supportedSchemaVersion.');
    }
    final id = str(m['id'], 'id', pattern: _idRe);
    final files = m['files'];
    if (files is! List || files.isEmpty || files.any((f) => f is! String)) {
      throw PackException(PackFailure.badValue, 'files must be a list of file names.');
    }
    return PackManifest(
      id: id,
      name: str(m['name'], 'name', max: 60),
      type: type,
      version: str(m['version'], 'version', pattern: _versionRe),
      author: str(m['author'], 'author', max: 80),
      description: str(m['description'], 'description', max: 400),
      licence: str(m['licence'], 'licence', max: 80),
      minAppVersion: str(m['min_app_version'], 'min_app_version', pattern: _versionRe),
      sha256: str(m['sha256'], 'sha256', pattern: _hashRe),
      files: List<String>.from(files),
    );
  }
}

/// Compares `a.b.c` versions. Returns <0, 0, >0.
int compareVersions(String a, String b) {
  final pa = a.split('.').map(int.parse).toList();
  final pb = b.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    final c = pa[i].compareTo(pb[i]);
    if (c != 0) return c;
  }
  return 0;
}

// ---- strict helpers shared with schemas.dart ----

/// A JSON object whose keys are exactly [required] plus any of [optional].
Map<String, dynamic> strictObject(
  Object? v,
  String where, {
  Set<String> required = const {},
  Set<String> optional = const {},
}) {
  if (v is! Map) {
    throw PackException(PackFailure.badValue, '$where must be an object.');
  }
  for (final k in v.keys) {
    if (k is! String || !(required.contains(k) || optional.contains(k))) {
      throw PackException(PackFailure.unknownKey, '$where has an unknown key "$k".');
    }
  }
  for (final k in required) {
    if (!v.containsKey(k)) {
      throw PackException(PackFailure.missingKey, '$where is missing "$k".');
    }
  }
  return Map<String, dynamic>.from(v);
}

final RegExp _control = RegExp(r'[\u0000-\u001F\u007F]');

String str(Object? v, String where, {int max = 200, RegExp? pattern}) {
  if (v is! String || v.trim().isEmpty || v.length > max || _control.hasMatch(v)) {
    throw PackException(PackFailure.badValue,
        '$where must be plain text of 1 to $max characters.');
  }
  if (pattern != null && !pattern.hasMatch(v)) {
    throw PackException(PackFailure.badValue, '$where is not in the expected format.');
  }
  return v;
}

num number(Object? v, String where, num min, num max) {
  if (v is! num || v.isNaN || v < min || v > max) {
    throw PackException(
        PackFailure.badValue, '$where must be a number from $min to $max.');
  }
  return v;
}

String oneOf(Object? v, String where, Set<String> allowed) {
  if (v is! String || !allowed.contains(v)) {
    throw PackException(
        PackFailure.badValue, '$where must be one of ${allowed.join(', ')}.');
  }
  return v;
}
