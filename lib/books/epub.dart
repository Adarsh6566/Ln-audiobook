/// Reads an EPUB: its title, its table of contents (EPUB 3 nav or EPUB 2
/// NCX), and the text of each chapter. The table of contents is the chapter
/// list; when a book has none, every document in reading order becomes one.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:xml/xml.dart';

import '../web/page_blocks.dart';
import 'imported_book.dart';

class EpubFormatError implements Exception {
  final String message;

  const EpubFormatError(this.message);

  @override
  String toString() => 'Not a readable EPUB: $message';
}

class _TocEntry {
  final String title;
  final int spine;
  final String? fragment;

  const _TocEntry(this.title, this.spine, this.fragment);
}

/// Parses [bytes] into a book with every chapter's text extracted.
ImportedBook readEpub(List<int> bytes) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (e) {
    throw const EpubFormatError('the file is not a ZIP archive');
  }
  String? text(String path) {
    final file = zip.findFile(path);
    return file == null ? null : utf8.decode(file.content, allowMalformed: true);
  }

  final container = text('META-INF/container.xml');
  if (container == null) throw const EpubFormatError('missing container.xml');
  final XmlDocument containerDoc;
  final XmlDocument opf;
  final Uri base;
  try {
    containerDoc = XmlDocument.parse(container);
    final opfPath = containerDoc
        .findAllElements('rootfile')
        .firstOrNull
        ?.getAttribute('full-path');
    final opfText = opfPath == null ? null : text(opfPath);
    if (opfText == null) throw const EpubFormatError('missing package file');
    opf = XmlDocument.parse(opfText);
    base = Uri.parse(opfPath!);
  } on XmlException {
    // Encrypted (DRM) books fail here too, since their XML is ciphertext.
    if (zip.findFile('META-INF/encryption.xml') != null) {
      throw const EpubFormatError(
          'this book has DRM copy protection and cannot be opened');
    }
    throw const EpubFormatError('the EPUB package file is damaged');
  } on EpubFormatError {
    rethrow;
  }

  String meta(String name) =>
      opf.findAllElements(name, namespaceUri: '*').firstOrNull?.innerText.trim() ?? '';
  final title = meta('title');
  final author = meta('creator');

  // Manifest: id → (path, properties); spine: reading order of paths.
  final manifest = <String, (String, String)>{};
  for (final item in opf.findAllElements('item', namespaceUri: '*')) {
    final id = item.getAttribute('id');
    final href = item.getAttribute('href');
    if (id == null || href == null) continue;
    manifest[id] = (_resolve(base, href), item.getAttribute('properties') ?? '');
  }
  final spineEl = opf.findAllElements('spine', namespaceUri: '*').firstOrNull;
  final spine = <String>[
    for (final ref in spineEl?.findElements('itemref', namespaceUri: '*') ?? <XmlElement>[])
      if (ref.getAttribute('linear') != 'no' && manifest[ref.getAttribute('idref')] != null)
        manifest[ref.getAttribute('idref')]!.$1,
  ];
  if (spine.isEmpty) throw const EpubFormatError('empty reading order');

  final toc = _readNav(manifest, text, spine) ??
      _readNcx(spineEl?.getAttribute('toc'), manifest, text, spine) ??
      const <_TocEntry>[];

  // Parse each spine document once.
  final docs = <int, _Doc>{};
  _Doc doc(int i) => docs[i] ??= _Doc(text(spine[i]) ?? '', spine[i]);

  final chapters = <ImportedChapter>[];
  if (toc.length >= 2) {
    for (var i = 0; i < toc.length; i++) {
      final start = toc[i];
      final end = i + 1 < toc.length ? toc[i + 1] : null;
      final paragraphs = <String>[];
      final lastSpine = end == null ? spine.length - 1 : end.spine;
      for (var s = start.spine; s <= lastSpine; s++) {
        final d = doc(s);
        final from = s == start.spine ? d.positionOf(start.fragment) : 0;
        // The next chapter starts at the top of its document: stop before it.
        if (end != null && s == end.spine && end.fragment == null) break;
        final to = end != null && s == end.spine
            ? d.positionOf(end.fragment)
            : 1 << 30;
        paragraphs.addAll(d.textBetween(from, to));
      }
      chapters.add(_chapter(start.title, paragraphs));
    }
  } else {
    for (var s = 0; s < spine.length; s++) {
      final paragraphs = doc(s).textBetween(0, 1 << 30);
      if (paragraphs.isEmpty) continue;
      final heading = doc(s).firstHeading ?? 'Section ${chapters.length + 1}';
      chapters.add(_chapter(heading, paragraphs));
    }
  }
  if (chapters.every((c) => c.paragraphs!.isEmpty)) {
    throw const EpubFormatError('no text found (is it a picture book?)');
  }
  return ImportedBook(
      title.isEmpty ? 'Untitled book' : title, author.isEmpty ? null : author, chapters);
}

ImportedChapter _chapter(String title, List<String> paragraphs) {
  final words = paragraphs.fold(0, (n, p) => n + p.split(' ').length);
  return ImportedChapter(title.trim(),
      paragraphs: paragraphs, skippable: looksSkippable(title, words));
}

String _resolve(Uri base, String href) =>
    Uri.decodeFull(base.resolve(href).path).replaceFirst(RegExp(r'^/'), '');

(String, String?) _splitHref(Uri base, String href) {
  final hash = href.indexOf('#');
  final path = hash < 0 ? href : href.substring(0, hash);
  final fragment = hash < 0 ? null : href.substring(hash + 1);
  return (_resolve(base, path), fragment);
}

List<_TocEntry>? _entries(
    Iterable<(String, String)> items, Uri base, List<String> spine) {
  final out = <_TocEntry>[];
  final seen = <String>{};
  for (final (label, href) in items) {
    final (path, fragment) = _splitHref(base, href);
    final s = spine.indexOf(path);
    if (s < 0 || label.trim().isEmpty) continue;
    // Several entries pointing at the same spot would make empty chapters
    // (nested lists often repeat a target, not only next to each other).
    if (!seen.add('$s#${fragment ?? ''}')) continue;
    // Entries must move forward through the book.
    if (out.isNotEmpty && s < out.last.spine) continue;
    out.add(_TocEntry(label.replaceAll(RegExp(r'\s+'), ' ').trim(), s, fragment));
  }
  return out.isEmpty ? null : out;
}

/// EPUB 3: the manifest item with properties="nav", its <nav epub:type="toc">.
List<_TocEntry>? _readNav(Map<String, (String, String)> manifest,
    String? Function(String) text, List<String> spine) {
  final nav = manifest.values.where((m) => m.$2.split(' ').contains('nav')).firstOrNull;
  if (nav == null) return null;
  final source = text(nav.$1);
  if (source == null) return null;
  // The lenient HTML parser: nav files often use entities like &nbsp; that
  // strict XML rejects.
  final navs = html_parser.parse(source).querySelectorAll('nav');
  final tocNav = navs
          .where((n) => (n.attributes['epub:type'] ?? '').contains('toc'))
          .firstOrNull ??
      navs.firstOrNull;
  if (tocNav == null) return null;
  final links = tocNav
      .querySelectorAll('a')
      .map((a) => (a.text, a.attributes['href'] ?? ''));
  return _entries(links, Uri.parse(nav.$1), spine);
}

/// EPUB 2: the NCX file named by `<spine toc="…">`, its navPoints in order.
List<_TocEntry>? _readNcx(String? tocId, Map<String, (String, String)> manifest,
    String? Function(String) text, List<String> spine) {
  final ncxPath = manifest[tocId]?.$1 ??
      manifest.values.where((m) => m.$1.endsWith('.ncx')).firstOrNull?.$1;
  if (ncxPath == null) return null;
  final source = text(ncxPath);
  if (source == null) return null;
  final XmlDocument xml;
  try {
    xml = XmlDocument.parse(source);
  } on XmlException {
    return null;
  }
  final points = xml.findAllElements('navPoint', namespaceUri: '*').map((p) => (
        p.findElements('navLabel', namespaceUri: '*').firstOrNull?.innerText ?? '',
        p.findElements('content', namespaceUri: '*').firstOrNull?.getAttribute('src') ?? '',
      ));
  return _entries(points, Uri.parse(ncxPath), spine);
}

/// One XHTML document, with blocks positioned in document order so a
/// chapter can start or stop at a fragment id mid-document.
class _Doc {
  final List<(int, Block)> _blocks;
  final Map<dom.Element, int> _order;
  final dom.Document _document;

  factory _Doc(String source, String path) {
    final page = PageBlocks.parse(source, Uri.parse('epub:///$path'));
    final order = <dom.Element, int>{};
    void walk(dom.Element e) {
      order[e] = order.length;
      for (final c in e.children) {
        walk(c);
      }
    }

    final root = page.document.documentElement;
    if (root != null) walk(root);
    return _Doc._([for (final b in page.blocks) (order[b.owner] ?? 0, b)], order,
        page.document);
  }

  _Doc._(this._blocks, this._order, this._document);

  /// Document-order position of the element with id [fragment] (0 if none).
  int positionOf(String? fragment) {
    if (fragment == null) return 0;
    final target = _document.getElementById(fragment);
    return target == null ? 0 : _order[target] ?? 0;
  }

  List<String> textBetween(int from, int to) => [
        for (final (pos, b) in _blocks)
          if (pos >= from && pos < to) b.text,
      ];

  String? get firstHeading {
    for (final (_, b) in _blocks) {
      if (RegExp(r'^h[1-3]$').hasMatch(b.tag)) return b.text;
    }
    return null;
  }
}

/// Cover art bytes (JPEG/PNG) from an EPUB, or null. EPUB 3 marks the
/// manifest item with properties="cover-image"; EPUB 2 points at it with
/// <meta name="cover"> or a guide reference. Lenient by design: anything
/// unreadable means "no cover", never an error (import already validated
/// the book).
Uint8List? findEpubCover(List<int> bytes) {
  try {
    final zip = ZipDecoder().decodeBytes(bytes);
    String? text(String path) {
      final file = zip.findFile(path);
      return file == null
          ? null
          : utf8.decode(file.content, allowMalformed: true);
    }

    final container = text('META-INF/container.xml');
    if (container == null) return null;
    final opfPath = XmlDocument.parse(container)
        .findAllElements('rootfile')
        .firstOrNull
        ?.getAttribute('full-path');
    final opfText = opfPath == null ? null : text(opfPath);
    if (opfText == null) return null;
    final opf = XmlDocument.parse(opfText);
    final base = Uri.parse(opfPath!);
    final metaId = opf
        .findAllElements('meta', namespaceUri: '*')
        .where((m) => m.getAttribute('name') == 'cover')
        .firstOrNull
        ?.getAttribute('content');
    String? coverPath;
    for (final item in opf.findAllElements('item', namespaceUri: '*')) {
      final id = item.getAttribute('id');
      final href = item.getAttribute('href');
      if (id == null || href == null) continue;
      final props = item.getAttribute('properties') ?? '';
      if (props.split(' ').contains('cover-image')) {
        coverPath ??= _resolve(base, href);
      }
      if (id == metaId) coverPath ??= _resolve(base, href);
    }
    coverPath ??= opf
        .findAllElements('reference', namespaceUri: '*')
        .where((r) => r.getAttribute('type') == 'cover')
        .map((r) => r.getAttribute('href'))
        .whereType<String>()
        .map((h) => _resolve(base, h))
        .firstOrNull;
    if (coverPath == null) return null;
    final content = zip.findFile(coverPath)?.content;
    if (content == null) return null;
    final data =
        content is Uint8List ? content : Uint8List.fromList(content);
    return _looksLikeImage(data) ? data : null;
  } catch (_) {
    return null;
  }
}

bool _looksLikeImage(Uint8List data) {
  if (data.length < 12) return false;
  // JPEG or PNG magic.
  return (data[0] == 0xFF && data[1] == 0xD8) ||
      (data[0] == 0x89 &&
          data[1] == 0x50 &&
          data[2] == 0x4E &&
          data[3] == 0x47);
}
