/// CleanDoc: the one clean string that display, speech and highlight offsets
/// all share. Pure Dart (no Flutter, no IO) so it can run in an isolate and
/// be unit-tested on fixtures.
///
/// Pipeline order matters (see "Lumen consolidated requirements" 4.1):
/// parse -> drop junk and hidden nodes -> take text from the parsed tree
/// (the parser already decoded entities, so nothing is decoded a second
/// time) -> normalise -> classify (delete / fold / mute).
library;

import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// Bump when any rule here changes; stored positions re-anchor on mismatch.
const cleanerVersion = 1;

enum BlockType { paragraph, heading, listItem, quote, sceneBreak, image }

/// story is spoken; note (author/translator) is folded and not spoken;
/// chrome and watermark never reach [CleanDoc.plain] (they are deleted),
/// but muted uncertain items keep their role for the audit sheet.
enum BlockRole { story, note, muted }

class CleanBlock {
  final BlockType type;
  final int start;
  final int end;
  final BlockRole role;

  const CleanBlock(this.type, this.start, this.end, this.role);

  bool get speak => role == BlockRole.story && type != BlockType.image;
}

/// What was removed and why. Never the removed text itself (living books).
class RemovedItem {
  final String rule;
  final String reason;
  final int length;
  final String hash;

  const RemovedItem(this.rule, this.reason, this.length, this.hash);
}

class CleanDoc {
  final int version;
  final String plain;
  final List<CleanBlock> blocks;
  final List<RemovedItem> removed;

  const CleanDoc(this.version, this.plain, this.blocks, this.removed);

  String textOf(CleanBlock b) => plain.substring(b.start, b.end);

  /// Text that should be synthesised, one entry per spoken block.
  List<String> get spokenParagraphs =>
      [for (final b in blocks) if (b.speak) textOf(b)];

  /// Ranges inside [plain] that are shown but never spoken.
  List<(int, int)> get muteSpans => [
        for (final b in blocks)
          if (!b.speak && b.type != BlockType.image) (b.start, b.end),
      ];
}

// ---------------------------------------------------------------- entry ---

/// Cleans [payload] (HTML, XHTML, plain text or JSON wrapping HTML).
/// [rootSelector] is a template's chapter container, if one is known.
CleanDoc cleanPayload(String payload, {String? rootSelector}) {
  final removed = <RemovedItem>[];
  var text = _unwrapJson(payload);
  if (!_looksLikeMarkup(text)) {
    // Double-encoded HTML: tags arrive as &lt;p&gt;. Decode entities once,
    // and only when no real tag is present.
    if (RegExp(r'&lt;\s*/?\s*[a-zA-Z]').hasMatch(text)) {
      text = html_parser.parseFragment(text).text ?? text;
    }
  }
  if (!_looksLikeMarkup(text)) return _fromPlain(text, removed);
  return _fromHtml(text, rootSelector, removed);
}

/// Idempotence helper: cleaning clean output is a no-op.
CleanDoc cleanPlain(String text) => _fromPlain(text, <RemovedItem>[]);

final _tagLike = RegExp(r'<(/?[a-zA-Z][a-zA-Z0-9-]*|!--|!DOCTYPE)',
    caseSensitive: false);

bool _looksLikeMarkup(String s) => _tagLike.hasMatch(s);

String _unwrapJson(String payload) {
  final t = payload.trimLeft();
  if (!t.startsWith('{') && !t.startsWith('[')) return payload;
  try {
    final v = jsonDecode(t);
    String? best;
    void walk(Object? o) {
      if (o is String) {
        if (best == null || o.length > best!.length) best = o;
      } else if (o is Map) {
        o.values.forEach(walk);
      } else if (o is List) {
        o.forEach(walk);
      }
    }

    walk(v);
    return best ?? payload;
  } on FormatException {
    return payload;
  }
}

// -------------------------------------------------------------- HTML ---

const _dropTags = {
  'script', 'style', 'noscript', 'iframe', 'svg', 'template', 'object',
  'embed', 'canvas',
};

const _blockTags = {
  'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'blockquote', 'hr',
};

CleanDoc _fromHtml(
    String html, String? rootSelector, List<RemovedItem> removed) {
  final doc = html_parser.parse(html);
  // Read simple style rules before <style> is dropped.
  final hiddenRules = _hiddenClassRules(doc);

  Element root = doc.body ?? doc.documentElement!;
  if (rootSelector != null) {
    try {
      root = doc.querySelector(rootSelector) ?? root;
    } catch (_) {
      // A bad selector falls back to the whole body.
    }
  }

  for (final n in doc.querySelectorAll('*').toList()) {
    if (n.localName != null && _dropTags.contains(n.localName)) n.remove();
  }
  _removeComments(doc);
  for (final n in doc.querySelectorAll('*').toList()) {
    final tag = n.localName;
    if (identical(n, root) || tag == 'html' || tag == 'body' || tag == 'head') {
      continue;
    }
    // A node inside an already-removed ancestor is gone; don't log it twice.
    if (!_attached(n, doc)) continue;
    final why = _hiddenReason(n, hiddenRules, root);
    if (why != null) {
      removed.add(_removal('hidden:$why', why, n.text));
      n.remove();
    }
  }

  final raw = <_Raw>[];
  _collect(root, raw);
  return _assemble(raw, removed);
}

void _removeComments(Node node) {
  for (final c in node.nodes.toList()) {
    if (c.nodeType == Node.COMMENT_NODE) {
      c.remove();
    } else {
      _removeComments(c);
    }
  }
}

class _Raw {
  final BlockType type;
  final String text;
  const _Raw(this.type, this.text);
}

void _collect(Element e, List<_Raw> out) {
  final buf = StringBuffer();
  void flush() {
    final t = buf.toString();
    buf.clear();
    if (t.trim().isNotEmpty) out.add(_Raw(BlockType.paragraph, t));
  }

  void walk(Node n) {
    if (n is Text) {
      buf.write(n.text);
    } else if (n is Element) {
      final tag = n.localName;
      if (tag == 'br') {
        buf.write(' ');
      } else if (tag == 'img') {
        flush();
        out.add(const _Raw(BlockType.image, ''));
      } else if (tag == 'hr') {
        flush();
        out.add(const _Raw(BlockType.sceneBreak, '* * *'));
      } else if (_blockTags.contains(tag) && !_hasBlockDescendant(n)) {
        flush();
        final type = switch (tag) {
          'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6' => BlockType.heading,
          'li' => BlockType.listItem,
          'blockquote' => BlockType.quote,
          _ => BlockType.paragraph,
        };
        out.add(_Raw(type, n.text));
      } else if (_blockTags.contains(tag) || _isContainer(tag)) {
        flush();
        _collect(n, out);
      } else {
        for (final c in n.nodes) {
          walk(c);
        }
      }
    }
  }

  for (final c in e.nodes) {
    walk(c);
  }
  flush();
}

bool _isContainer(String? tag) => const {
      'div', 'section', 'article', 'main', 'body', 'ul', 'ol', 'figure',
      'table', 'tbody', 'tr', 'td', 'th', 'header', 'footer', 'aside',
      'center',
    }.contains(tag);

bool _attached(Element e, Document doc) {
  // documentElement's own parent is not always the Document, so stop at it.
  for (Node? cur = e; cur != null; cur = cur.parent) {
    if (identical(cur, doc) || identical(cur, doc.documentElement)) return true;
  }
  return false;
}

bool _hasBlockDescendant(Element e) {
  for (final d in e.querySelectorAll('*')) {
    if (_blockTags.contains(d.localName) || d.localName == 'img') return true;
  }
  return false;
}

// ----------------------------------------------------- hidden nodes (T1) ---

Map<String, bool> _hiddenClassRules(Document doc) {
  final rules = <String, bool>{};
  for (final s in doc.querySelectorAll('style')) {
    for (final m
        in RegExp(r'([.#][A-Za-z_][\w-]*)\s*\{([^}]*)\}').allMatches(s.text)) {
      if (_declarationsHide(m.group(2)!)) rules[m.group(1)!] = true;
    }
  }
  return rules;
}

final _streamedSegmentId = RegExp(r'^S:[0-9a-z]+$');

String? _hiddenReason(Element e, Map<String, bool> rules, Element root) {
  final a = e.attributes;
  if (a.containsKey('hidden') &&
      !(_streamedSegmentId.hasMatch(e.id) && a['aria-hidden'] != 'true')) {
    return 'hidden attribute';
  }
  if (a['aria-hidden'] == 'true' && !_isAncestorOf(e, root)) {
    return 'aria-hidden';
  }
  final style = a['style'];
  if (style != null && _declarationsHide(style)) return 'inline style';
  for (final c in e.classes) {
    if (rules['.$c'] == true) return 'class rule';
  }
  if (e.id.isNotEmpty && rules['#${e.id}'] == true) return 'id rule';
  return null;
}

bool _isAncestorOf(Element e, Element other) {
  for (Element? cur = other; cur != null; cur = cur.parent) {
    if (identical(cur, e)) return true;
  }
  return false;
}

/// True when a CSS declaration block hides text from the eye.
bool _declarationsHide(String css) {
  final d = <String, String>{};
  for (final part in css.split(';')) {
    final i = part.indexOf(':');
    if (i < 0) continue;
    d[part.substring(0, i).trim().toLowerCase()] =
        part.substring(i + 1).replaceAll('!important', '').trim().toLowerCase();
  }
  if (d['display'] == 'none') return true;
  if (d['visibility'] == 'hidden' || d['visibility'] == 'collapse') return true;
  final op = double.tryParse(d['opacity'] ?? '');
  if (op != null && op == 0) return true;
  final fs = RegExp(r'^(-?[\d.]+)(px|pt|em|rem|%)?$').firstMatch(d['font-size'] ?? '');
  if (fs != null) {
    final v = double.tryParse(fs.group(1)!) ?? 1;
    if (v == 0) return true;
    if ((fs.group(2) == 'px' || fs.group(2) == null) && v < 1) return true;
  }
  if (d['color'] == 'transparent') return true;
  for (final k in const ['text-indent', 'left', 'top', 'margin-left']) {
    final m = RegExp(r'^(-[\d.]+)(px|em|rem|vw|%)').firstMatch(d[k] ?? '');
    if (m != null && (double.tryParse(m.group(1)!) ?? 0) <= -999) return true;
  }
  bool zero(String? v) => v != null && RegExp(r'^0(px|em|rem|%)?$').hasMatch(v);
  if ((zero(d['width']) || zero(d['height'])) &&
      (d['overflow'] == 'hidden' || d['overflow-x'] == 'hidden')) {
    return true;
  }
  return false;
}

// ------------------------------------------------------------ plain ---

CleanDoc _fromPlain(String text, List<RemovedItem> removed) {
  final raw = <_Raw>[
    for (final line in text.split(RegExp(r'\r?\n')))
      if (line.trim().isNotEmpty)
        _Raw(_sceneBreak.hasMatch(line.trim())
            ? BlockType.sceneBreak
            : BlockType.paragraph, line),
  ];
  return _assemble(raw, removed);
}

final _sceneBreak = RegExp(r'^[\s*\-_~=#◇◆•·○●]{3,}$');

// --------------------------------------------------------- assemble ---

CleanDoc _assemble(List<_Raw> raw, List<RemovedItem> removed) {
  final plain = StringBuffer();
  final blocks = <CleanBlock>[];
  for (final r in raw) {
    if (r.type == BlockType.image) {
      blocks.add(CleanBlock(r.type, plain.length, plain.length, BlockRole.muted));
      continue;
    }
    var t = normalizeText(r.text);
    if (t.isEmpty) continue;
    var role = BlockRole.story;
    if (r.type != BlockType.sceneBreak) {
      t = deleteBoilerplate(t, removed);
      if (t.isEmpty) continue;
      role = classifyBlock(t);
    }
    if (plain.isNotEmpty) plain.write('\n');
    final start = plain.length;
    plain.write(t);
    blocks.add(CleanBlock(r.type, start, plain.length, role));
  }
  return CleanDoc(cleanerVersion, plain.toString(), blocks, removed);
}

// ------------------------------------------------------- normalising ---

bool _latinAlnum(int? c) =>
    c != null &&
    ((c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A));

/// Zero-width handling that keeps Indic and Arabic-script shaping intact:
/// U+200B, U+FEFF, U+2060 and U+00AD always go; ZWNJ/ZWJ (U+200C/U+200D) go
/// only between two Latin letters or digits, the watermark pattern.
String stripZeroWidth(String s) {
  final runes = s.runes.toList();
  final out = StringBuffer();
  for (var i = 0; i < runes.length; i++) {
    final c = runes[i];
    if (c == 0x200B || c == 0xFEFF || c == 0x2060 || c == 0x00AD) continue;
    if (c == 0x200C || c == 0x200D) {
      var j = i - 1;
      while (j >= 0 && (runes[j] == 0x200C || runes[j] == 0x200D)) {
        j--;
      }
      var k = i + 1;
      while (k < runes.length && (runes[k] == 0x200C || runes[k] == 0x200D)) {
        k++;
      }
      final before = j >= 0 ? runes[j] : null;
      final after = k < runes.length ? runes[k] : null;
      if (_latinAlnum(before) && _latinAlnum(after)) continue;
    }
    out.writeCharCode(c);
  }
  return out.toString();
}

/// Soft hyphen and zero-width junk out, whitespace collapsed. Quotes and
/// dashes are left alone: rewriting them would change every cache key.
String normalizeText(String s) =>
    stripZeroWidth(s.replaceAll(' ', ' ')).replaceAll(RegExp(r'\s+'), ' ').trim();

// ------------------------------------------------------- boilerplate ---

// Signals. A delete needs two different kinds; one alone only mutes.
final _hostLike = RegExp(
    r'\b[a-z0-9][a-z0-9-]{2,}\s?\.\s?(?:com|net|org|io|to|me|co|cc|xyz|site|app)\b',
    caseSensitive: false);
final _url = RegExp(r'(?:https?://|www\.)\S+', caseSensitive: false);
final _cta = RegExp(
    r'\b(?:read (?:the )?latest|latest chapters?|read (?:it )?(?:only )?(?:on|at)|'
    r'find (?:the )?(?:original|latest)|support (?:the )?(?:author|translator)|'
    r'unofficial|stolen|visit|patreon|updated (?:on|at|from)|only (?:on|at)|'
    r'original (?:novel|story|source)|translated (?:and published )?(?:by|on|at)|'
    r'official (?:site|website|version|release))\b',
    caseSensitive: false);

int _signals(String s) {
  final collapsed = s.replaceAll(RegExp(r'[​-‍⁠﻿]'), '');
  var n = 0;
  if (_hostLike.hasMatch(collapsed) || _url.hasMatch(collapsed)) n++;
  if (_cta.hasMatch(collapsed)) n++;
  return n;
}

bool _hasHostOrUrl(String s) => _hostLike.hasMatch(s) || _url.hasMatch(s);

final _noteStart = RegExp(
    r"^\s*[\[(<]?\s*(?:a\s*/\s*n|t\s*/\s*n|tl\s*note|translator'?s? note|author'?s? note|editor'?s? note)\b",
    caseSensitive: false);

/// Sentence-level delete: a sentence with two signals (host or URL, plus a
/// call-to-action) is removed and logged. A story sentence that merely
/// says "official" has one signal at most and survives.
String deleteBoilerplate(String block, List<RemovedItem> removed) {
  final parts = block.split(RegExp(r'(?<=[.!?…])\s+'));
  final keep = <String>[];
  for (final s in parts) {
    if (_signals(s) >= 2) {
      removed.add(_removal('boilerplate:host+cta', 'host or link plus call-to-action', s));
    } else {
      keep.add(s);
    }
  }
  return keep.join(' ');
}

BlockRole classifyBlock(String text) {
  if (_noteStart.hasMatch(text)) return BlockRole.note;
  // One signal that is a host or link: unsure, so mute rather than delete.
  if (_hasHostOrUrl(text) && text.length < 160) return BlockRole.muted;
  return BlockRole.story;
}

RemovedItem _removal(String rule, String reason, String text) =>
    RemovedItem(rule, reason, text.length, _fnv(text));

String _fnv(String s) {
  var h = 0xcbf29ce484222325;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  String half(int v) => (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
  return half(h >>> 32) + half(h);
}

// --------------------------------------------------------- anchors ---

/// A reading position that survives a cleaner change: the offset, plus the
/// text just after it, plus the cleaner version that produced it.
class TextAnchor {
  final int offset;
  final String prefix;
  final int version;

  const TextAnchor(this.offset, this.prefix, this.version);

  factory TextAnchor.at(String plain, int offset) {
    final o = offset.clamp(0, plain.length);
    final end = (o + 24).clamp(0, plain.length);
    return TextAnchor(o, plain.substring(o, end), cleanerVersion);
  }

  Map<String, Object> toJson() =>
      {'offset': offset, 'prefix': prefix, 'version': version};

  factory TextAnchor.fromJson(Map j) => TextAnchor(
      (j['offset'] as num?)?.toInt() ?? 0,
      j['prefix'] as String? ?? '',
      (j['version'] as num?)?.toInt() ?? 0);

  /// Offset in [plain]. Same version: just clamp. Different version: find
  /// the stored text near the old offset, else clamp to the nearest
  /// sentence start so the highlight never lands outside the text.
  int resolve(String plain) {
    final clamped = offset.clamp(0, plain.length);
    if (version == cleanerVersion) return clamped;
    if (prefix.isNotEmpty) {
      var best = -1;
      var from = 0;
      while (true) {
        final i = plain.indexOf(prefix, from);
        if (i < 0) break;
        if (best < 0 || (i - offset).abs() < (best - offset).abs()) best = i;
        from = i + 1;
      }
      if (best >= 0) return best;
    }
    final before = plain.lastIndexOf(RegExp(r'[.!?…]\s'), clamped);
    return before < 0 ? 0 : (before + 2).clamp(0, plain.length);
  }
}

/// Plain-text entry used by the reader: the same zero-width and boilerplate
/// rules, applied to paragraphs that are already text. Deleted items are
/// returned in [removedOut] when given.
List<String> cleanParagraphs(List<String> paragraphs,
    [List<RemovedItem>? removedOut]) {
  final removed = removedOut ?? <RemovedItem>[];
  final out = <String>[];
  for (final p in paragraphs) {
    // Keep scene-break lines exactly as they are.
    if (_sceneBreak.hasMatch(p.trim())) {
      out.add(p);
      continue;
    }
    final t = deleteBoilerplate(stripZeroWidth(p).replaceAll(' ', ' '), removed);
    if (t.trim().isNotEmpty) out.add(t.trim());
  }
  return out;
}
