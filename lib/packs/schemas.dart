/// Strict per-type schemas for a pack's `data.json` (Section 10.3 rules 1,
/// 5, 6, 8). Each parser returns an immutable typed payload or throws a
/// [PackException]. There is deliberately no regex field, no URL field and
/// no free-form map anywhere in here.
library;

import 'contrast.dart';
import 'limits.dart';
import 'manifest.dart';
import 'pack_error.dart';
import 'svg_sanitizer.dart';

sealed class PackPayload {
  const PackPayload();
}

class ThemePayload extends PackPayload {
  const ThemePayload(this.dark, this.colors, this.adjustments);

  final bool dark;

  /// Final colours (after the contrast clamp), `#RRGGBB`.
  final Map<String, String> colors;

  /// What the clamp changed, e.g. "onBackground #777777 -> #5C5C5C".
  final List<String> adjustments;
}

class TextPresetPayload extends PackPayload {
  const TextPresetPayload({
    this.fontFamily,
    this.fontFile,
    this.fontLicence,
    this.fontSize,
    this.lineSpacing,
    this.margins,
  });

  final String? fontFamily;
  final String? fontFile;
  final String? fontLicence;
  final double? fontSize;
  final double? lineSpacing;
  final double? margins;
}

class SkipRulesPayload extends PackPayload {
  const SkipRulesPayload(this.phrases);
  final List<String> phrases;
}

class PronunciationEntry {
  const PronunciationEntry(this.word, this.say);
  final String word;
  final String say;
}

class PronunciationPayload extends PackPayload {
  const PronunciationPayload(this.entries);
  final List<PronunciationEntry> entries;
}

class VoicePresetPayload extends PackPayload {
  const VoicePresetPayload({
    required this.voiceId,
    required this.speed,
    required this.pauseScale,
    this.language,
    this.bookType,
  });
  final String voiceId;
  final double speed;
  final double pauseScale;
  final String? language;
  final String? bookType;
}

class ShelfPresetPayload extends PackPayload {
  const ShelfPresetPayload({this.sort, this.filter, this.layout});
  final String? sort;
  final String? filter;
  final String? layout;
}

class CoverEntry {
  const CoverEntry(this.id, this.name, this.svg, this.palette);
  final String id;
  final String name;

  /// Sanitised SVG source.
  final String svg;
  final List<String> palette;
}

class CoverSetPayload extends PackPayload {
  const CoverSetPayload(this.covers);
  final List<CoverEntry> covers;
}

/// Theme colour keys. There is no key for error red or the amber position
/// colour, so a theme cannot change their meaning (unknown keys fail).
const Set<String> themeColorKeys = {
  'background', 'onBackground', 'surface', 'onSurface', 'primary',
  'onPrimary', 'readerBackground', 'readerText',
};

/// (foreground, background) pairs that must reach WCAG AA.
const List<(String, String)> _contrastPairs = [
  ('onBackground', 'background'),
  ('onSurface', 'surface'),
  ('onPrimary', 'primary'),
  ('readerText', 'readerBackground'),
];

final RegExp _fontFamilyRe = RegExp(r'^[A-Za-z0-9][A-Za-z0-9 _-]{0,63}$');
final RegExp _idLike = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$');

/// [readFile] returns a declared pack file's bytes as text (for SVGs) or
/// null when the file is not part of the pack.
PackPayload parsePayload(
  PackType type,
  Object? json, {
  required String? Function(String path) readText,
  required bool Function(String path) hasFile,
}) {
  switch (type) {
    case PackType.theme:
      return _theme(json);
    case PackType.textPreset:
      return _textPreset(json, hasFile);
    case PackType.skipRules:
      return SkipRulesPayload(
          _phrases(strictObject(json, 'data.json', required: {'phrases'})['phrases'], 'phrases'));
    case PackType.pronunciation:
      return _pronunciation(json);
    case PackType.voicePreset:
      return _voicePreset(json);
    case PackType.shelfPreset:
      return _shelf(json);
    case PackType.coverSet:
      return _covers(json, readText);
  }
}

PackPayload _theme(Object? json) {
  final m = strictObject(json, 'data.json',
      required: {'mode', 'colors'});
  final mode = oneOf(m['mode'], 'mode', {'light', 'dark'});
  final raw = strictObject(m['colors'], 'colors',
      required: {'background', 'onBackground'},
      optional: themeColorKeys.difference({'background', 'onBackground'}));
  final colors = <String, Rgb>{
    for (final e in raw.entries) e.key: Rgb.parse(e.value, 'colors.${e.key}')
  };
  final adjustments = <String>[];
  for (final (fg, bg) in _contrastPairs) {
    final f = colors[fg], b = colors[bg];
    if (f == null || b == null) continue;
    final fixed = clampForContrast(f, b);
    if (fixed.toHex() != f.toHex()) {
      adjustments.add('$fg ${f.toHex()} -> ${fixed.toHex()}');
      colors[fg] = fixed;
    }
  }
  return ThemePayload(
      mode == 'dark', {for (final e in colors.entries) e.key: e.value.toHex()}, adjustments);
}

PackPayload _textPreset(Object? json, bool Function(String) hasFile) {
  final m = strictObject(json, 'data.json', optional: {
    'fontFamily', 'fontFile', 'fontLicence', 'fontSize', 'lineSpacing', 'margins'
  });
  String? family, file, licence;
  if (m.containsKey('fontFile') && !m.containsKey('fontFamily')) {
    throw PackException(PackFailure.missingKey,
        'A font file needs a fontFamily to load it under.');
  }
  if (m.containsKey('fontFamily')) {
    family = str(m['fontFamily'], 'fontFamily', max: 64, pattern: _fontFamilyRe);
  }
  if (m.containsKey('fontFile')) {
    file = str(m['fontFile'], 'fontFile', max: maxPathLength);
    final ext = file.split('.').last.toLowerCase();
    if (ext != 'ttf' && ext != 'otf') {
      throw PackException(PackFailure.badFileType, 'fontFile must be a .ttf or .otf file.');
    }
    if (!hasFile(file)) {
      throw PackException(
          PackFailure.badValue, 'fontFile "$file" is not listed in the pack files.');
    }
    // Rule 5: a licence is required for any bundled font.
    if (!m.containsKey('fontLicence')) {
      throw PackException(
          PackFailure.missingKey, 'A bundled font needs a fontLicence.');
    }
  }
  if (m.containsKey('fontLicence')) {
    licence = str(m['fontLicence'], 'fontLicence', max: 80);
  }
  return TextPresetPayload(
    fontFamily: family,
    fontFile: file,
    fontLicence: licence,
    fontSize: m.containsKey('fontSize')
        ? number(m['fontSize'], 'fontSize', 12, 40).toDouble()
        : null,
    lineSpacing: m.containsKey('lineSpacing')
        ? number(m['lineSpacing'], 'lineSpacing', 1.0, 2.5).toDouble()
        : null,
    margins:
        m.containsKey('margins') ? number(m['margins'], 'margins', 0, 64).toDouble() : null,
  );
}

/// Plain phrases only: <= 80 chars, <= 2000 entries, no control characters.
List<String> _phrases(Object? v, String where) {
  if (v is! List || v.isEmpty || v.length > maxPhraseEntries) {
    throw PackException(PackFailure.badValue,
        '$where must be a list of 1 to $maxPhraseEntries phrases.');
  }
  return [for (final p in v) str(p, '$where entry', max: maxPhraseLength)];
}

PackPayload _pronunciation(Object? json) {
  final m = strictObject(json, 'data.json', required: {'entries'});
  final list = m['entries'];
  if (list is! List || list.isEmpty || list.length > maxPhraseEntries) {
    throw PackException(PackFailure.badValue,
        'entries must be a list of 1 to $maxPhraseEntries items.');
  }
  return PronunciationPayload([
    for (final e in list)
      () {
        final o = strictObject(e, 'pronunciation entry', required: {'word', 'say'});
        return PronunciationEntry(
          str(o['word'], 'word', max: maxPhraseLength),
          str(o['say'], 'say', max: maxPhraseLength),
        );
      }()
  ]);
}

PackPayload _voicePreset(Object? json) {
  final m = strictObject(json, 'data.json',
      required: {'voiceId', 'speed', 'pauseScale'},
      optional: {'language', 'bookType'});
  return VoicePresetPayload(
    voiceId: str(m['voiceId'], 'voiceId', max: 64, pattern: _idLike),
    speed: number(m['speed'], 'speed', 0.5, 2.5).toDouble(),
    pauseScale: number(m['pauseScale'], 'pauseScale', 0.5, 2.0).toDouble(),
    language: m.containsKey('language')
        ? str(m['language'], 'language', max: 16, pattern: _idLike)
        : null,
    bookType: m.containsKey('bookType')
        ? oneOf(m['bookType'], 'bookType', {'web', 'epub', 'pdf', 'photos'})
        : null,
  );
}

PackPayload _shelf(Object? json) {
  final m = strictObject(json, 'data.json', optional: {'sort', 'filter', 'layout'});
  return ShelfPresetPayload(
    sort: m.containsKey('sort')
        ? oneOf(m['sort'], 'sort', {'recent', 'title', 'progress'})
        : null,
    filter: m.containsKey('filter')
        ? oneOf(m['filter'], 'filter', {'all', 'inProgress', 'unread'})
        : null,
    layout:
        m.containsKey('layout') ? oneOf(m['layout'], 'layout', {'grid', 'list'}) : null,
  );
}

PackPayload _covers(Object? json, String? Function(String) readText) {
  final m = strictObject(json, 'data.json', required: {'covers'});
  final list = m['covers'];
  if (list is! List || list.isEmpty || list.length > maxCovers) {
    throw PackException(
        PackFailure.badValue, 'covers must be a list of 1 to $maxCovers items.');
  }
  final seen = <String>{};
  final out = <CoverEntry>[];
  for (final e in list) {
    final o = strictObject(e, 'cover',
        required: {'id', 'name', 'svg'}, optional: {'palette'});
    final id = str(o['id'], 'cover id', max: 64, pattern: _idLike);
    if (!seen.add(id)) {
      throw PackException(PackFailure.badValue, 'Cover id "$id" is used twice.');
    }
    final path = str(o['svg'], 'cover svg', max: maxPathLength);
    final text = readText(path);
    if (text == null) {
      throw PackException(
          PackFailure.badValue, 'Cover file "$path" is not listed in the pack files.');
    }
    final palette = <String>[];
    if (o.containsKey('palette')) {
      final p = o['palette'];
      if (p is! List || p.length > 6) {
        throw PackException(PackFailure.badValue, 'palette must have at most 6 colours.');
      }
      for (final c in p) {
        palette.add(Rgb.parse(c, 'palette colour').toHex());
      }
    }
    out.add(CoverEntry(id, str(o['name'], 'cover name', max: 60),
        sanitizeSvg(text).svg, palette));
  }
  return CoverSetPayload(out);
}
