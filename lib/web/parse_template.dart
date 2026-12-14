/// Parse templates: data-only descriptions of where a site keeps its story.
/// A repair agent (LLM) may only propose selectors and field paths; this file
/// is the gate. Unknown keys, positional selectors, regexes, URLs and scripts
/// are all rejected, so a prompt-injected or hallucinated answer can never
/// become behaviour. Pure Dart, no IO.
library;

import 'dart:convert';

class TemplateError implements Exception {
  final String message;
  const TemplateError(this.message);
  @override
  String toString() => message;
}

/// Keys the model may set.
const _mutableKeys = {'container', 'remove', 'title', 'api_field_path', 'html_field'};

/// Keys only the app sets. A model answer must leave them unchanged.
const _immutableKeys = {'template_id', 'match_host', 'version'};

const maxSelectorLength = 200;
const maxSelectors = 20;

// Subset every engine we use understands: tag, .class, #id, [attr=value],
// descendant and child combinators, commas. No pseudo-classes at all, which
// bans :nth-child, :nth-of-type, :has and friends in one rule.
final _selectorOk = RegExp(r'''^[A-Za-z0-9_\-.#\[\]="'*\s>,]+$''');
final _pathOk = RegExp(r'^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)*$');

class ParseTemplate {
  final String templateId;
  final String matchHost;
  final int version;
  final String container;
  final List<String> remove;
  final String? title;
  final String? apiFieldPath;
  final String? htmlField;

  const ParseTemplate({
    required this.templateId,
    required this.matchHost,
    this.version = 1,
    required this.container,
    this.remove = const [],
    this.title,
    this.apiFieldPath,
    this.htmlField,
  });

  Map<String, Object?> toJson() => {
        'template_id': templateId,
        'match_host': matchHost,
        'version': version,
        'container': container,
        'remove': remove,
        if (title != null) 'title': title,
        if (apiFieldPath != null) 'api_field_path': apiFieldPath,
        if (htmlField != null) 'html_field': htmlField,
      };

  ParseTemplate _next(Map<String, Object?> j) => ParseTemplate(
        templateId: templateId,
        matchHost: matchHost,
        version: version + 1,
        container: j['container'] as String? ?? container,
        remove: j.containsKey('remove')
            ? [...(j['remove'] as List).cast<String>()]
            : remove,
        title: j.containsKey('title') ? j['title'] as String? : title,
        apiFieldPath: j.containsKey('api_field_path')
            ? j['api_field_path'] as String?
            : apiFieldPath,
        htmlField:
            j.containsKey('html_field') ? j['html_field'] as String? : htmlField,
      );

  /// Validates a model answer against this template. Returns the proposed
  /// next version, or throws [TemplateError] with a readable reason. Never
  /// applies anything.
  ParseTemplate proposeFromModel(String modelOutput) {
    final Object? decoded;
    try {
      decoded = jsonDecode(stripFences(modelOutput));
    } on FormatException {
      throw const TemplateError('The answer was not valid JSON.');
    }
    if (decoded is! Map) throw const TemplateError('The answer was not an object.');
    final j = decoded.cast<String, Object?>();

    for (final k in j.keys) {
      if (!_mutableKeys.contains(k) && !_immutableKeys.contains(k)) {
        throw TemplateError('Unknown key "$k".');
      }
    }
    final self = toJson();
    for (final k in _immutableKeys) {
      if (j.containsKey(k) && j[k] != self[k]) {
        throw TemplateError('"$k" cannot be changed.');
      }
    }
    final changes = {
      for (final e in j.entries)
        if (_mutableKeys.contains(e.key)) e.key: e.value,
    };
    _validateMutable(changes);
    return _next(changes);
  }
}

void _validateMutable(Map<String, Object?> j) {
  final selectors = <String>[];
  if (j.containsKey('container')) {
    final c = j['container'];
    if (c is! String) throw const TemplateError('"container" must be a string.');
    selectors.add(c);
  }
  if (j.containsKey('remove')) {
    final r = j['remove'];
    if (r is! List || r.any((e) => e is! String)) {
      throw const TemplateError('"remove" must be a list of selectors.');
    }
    selectors.addAll(r.cast<String>());
  }
  if (j.containsKey('title')) {
    final t = j['title'];
    if (t != null && t is! String) throw const TemplateError('"title" must be a selector.');
    if (t is String) selectors.add(t);
  }
  if (selectors.length > maxSelectors) {
    throw const TemplateError('Too many selectors.');
  }
  for (final s in selectors) {
    checkSelector(s);
  }
  for (final k in const ['api_field_path', 'html_field']) {
    final v = j[k];
    if (v == null) continue;
    if (v is! String || !_pathOk.hasMatch(v) || v.length > maxSelectorLength) {
      throw TemplateError('"$k" must be a dotted field path.');
    }
  }
}

/// Throws [TemplateError] unless [s] is in the allowed selector subset.
void checkSelector(String s) {
  if (s.trim().isEmpty) throw const TemplateError('Empty selector.');
  if (s.length > maxSelectorLength) throw const TemplateError('Selector too long.');
  if (s.contains(':')) {
    throw TemplateError(
        'Selector "$s" uses a pseudo-class; positional selectors are not allowed.');
  }
  if (!_selectorOk.hasMatch(s)) {
    throw TemplateError('Selector "$s" has characters that are not allowed.');
  }
}

/// Removes ```json fences some models wrap around their answer.
String stripFences(String s) {
  final t = s.trim();
  final m = RegExp(r'^```[a-zA-Z]*\s*([\s\S]*?)\s*```$').firstMatch(t);
  return m == null ? t : m.group(1)!;
}

/// Keeps the active template and every earlier version. Applying a proposal
/// is compare-and-swap on the version, so two repairs cannot overwrite each
/// other silently, and any version can be restored.
class TemplateHistory {
  final List<ParseTemplate> _versions;

  TemplateHistory(ParseTemplate first) : _versions = [first];

  ParseTemplate get current => _versions.last;
  List<ParseTemplate> get versions => List.unmodifiable(_versions);

  /// Applies [proposal] only if it was derived from [expectedVersion], the
  /// version still active. Returns false when it lost the race.
  bool apply(ParseTemplate proposal, {required int expectedVersion}) {
    if (current.version != expectedVersion ||
        proposal.version != expectedVersion + 1) {
      return false;
    }
    _versions.add(proposal);
    return true;
  }

  /// Restores [version] as a new latest version (history is never rewritten).
  void rollbackTo(int version) {
    final old = _versions.firstWhere((t) => t.version == version,
        orElse: () => throw TemplateError('No version $version.'));
    _versions.add(old._next(old.toJson()));
  }
}
