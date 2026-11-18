/// Turns a web page into a flat, numbered list of text blocks. Everything
/// downstream (the heuristic, the AI, saved site recipes) talks about pages
/// in terms of these block numbers, never in terms of raw HTML.
library;

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

class Block {
  final int index;
  final String tag;
  final String text;

  /// The element whose content this block came from.
  final Element owner;

  /// Characters of [text] that sit inside links (menus are mostly links).
  final int linkChars;

  const Block(this.index, this.tag, this.text, this.owner, this.linkChars);

  double get linkDensity => text.isEmpty ? 0 : linkChars / text.length;
}

class PageLink {
  /// Visible text, title and aria-label, captured before junk removal (the
  /// label often sits in a `<button>` that gets stripped later).
  final List<String> labels;
  final Uri url;
  final Element element;

  const PageLink(this.labels, this.url, this.element);

  String get text => labels.where((l) => l.isNotEmpty).join(' ');
}

class PageBlocks {
  final Uri url;
  final Document document;
  final List<Block> blocks;
  final List<PageLink> links;

  /// Labels of links to places on the same page (`href="#ch3"`), in page
  /// order: when the page has a table of contents, this is it. Captured
  /// before junk removal, since contents often sit in a `<nav>`.
  final List<String> anchorLabels;

  PageBlocks._(
      this.url, this.document, this.blocks, this.links, this.anchorLabels);

  String get documentTitle =>
      _clean(document.querySelector('title')?.text ?? '');

  factory PageBlocks.parse(String html, Uri url) {
    final document = html_parser.parse(html);
    // Links first: "Next chapter" usually lives in a <nav>, which the junk
    // pass removes before the story text is collected.
    final links = _collectLinks(document, url);
    final anchors = _collectAnchorLabels(document);
    _removeJunk(document);
    final body = document.body ?? document.documentElement!;
    final collector = _Collector();
    collector.visit(body);
    return PageBlocks._(url, document, collector.blocks, links, anchors);
  }

  /// Blocks that sit inside [container] (inclusive), in page order.
  List<Block> blocksWithin(Element container) =>
      [for (final b in blocks) if (isWithin(b.owner, container)) b];
}

bool isWithin(Element e, Element container) {
  for (Element? cur = e; cur != null; cur = cur.parent) {
    if (identical(cur, container)) return true;
  }
  return false;
}

String _clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

const _junkTags = [
  'script', 'style', 'noscript', 'iframe', 'svg', 'canvas', 'form', 'button',
  'input', 'select', 'textarea', 'template', 'object', 'embed', 'nav',
];

void _removeJunk(Document document) {
  for (final tag in _junkTags) {
    for (final e in document.querySelectorAll(tag)) {
      e.remove();
    }
  }
  for (final e in document.querySelectorAll('[hidden], [aria-hidden="true"]')) {
    // React/Next.js streams parts of a page inside `<div hidden id="S:3">`
    // and reveals them with a script once they arrive. That is the page's
    // real content (often the whole chapter), not something kept out of sight.
    if (_isStreamedSegment(e)) continue;
    e.remove();
  }
  for (final e in document.querySelectorAll('[style]')) {
    final style = (e.attributes['style'] ?? '').replaceAll(' ', '').toLowerCase();
    if (style.contains('display:none') || style.contains('visibility:hidden')) {
      e.remove();
    }
  }
}

final _streamedSegmentId = RegExp(r'^S:[0-9a-z]+$');

bool _isStreamedSegment(Element e) =>
    e.attributes.containsKey('hidden') &&
    _streamedSegmentId.hasMatch(e.id) &&
    e.attributes['aria-hidden'] != 'true';

const _paragraphTags = {
  'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'blockquote', 'pre',
  'figcaption', 'dd', 'dt', 'td', 'th',
};

const _inlineTags = {
  'a', 'abbr', 'b', 'bdi', 'bdo', 'cite', 'code', 'data', 'del', 'dfn', 'em',
  'font', 'i', 'ins', 'kbd', 'mark', 'q', 's', 'samp', 'small', 'span',
  'strong', 'sub', 'sup', 'time', 'u', 'var', 'wbr', 'label', 'big', 'strike',
  'tt', 'center',
};

/// Walks the DOM. Paragraph-like elements become one block each; loose text
/// in containers (`<div>line<br>line</div>`, common on novel sites) is split
/// at `<br>` and block-level children.
class _Collector {
  final blocks = <Block>[];

  void visit(Element e) {
    final tag = e.localName ?? '';
    if (_paragraphTags.contains(tag) && !_hasBlockChild(e)) {
      _emit(tag, e, [e]);
      return;
    }
    var run = <Node>[];
    void flush() {
      if (run.isNotEmpty) _emit('text', e, run);
      run = <Node>[];
    }

    for (final node in e.nodes) {
      if (node is Text) {
        run.add(node);
      } else if (node is Element) {
        final childTag = node.localName ?? '';
        if (childTag == 'br' || childTag == 'hr') {
          flush();
        } else if (_inlineTags.contains(childTag) && !_hasBlockChild(node)) {
          run.add(node);
        } else {
          flush();
          visit(node);
        }
      }
    }
    flush();
  }

  bool _hasBlockChild(Element e) {
    for (final child in e.children) {
      final t = child.localName ?? '';
      if (!_inlineTags.contains(t) && t != 'br') return true;
      if (_hasBlockChild(child)) return true;
    }
    return false;
  }

  void _emit(String tag, Element owner, List<Node> nodes) {
    final buffer = StringBuffer();
    var linkChars = 0;
    for (final n in nodes) {
      final t = n.text ?? '';
      buffer.write(t);
      if (n is Element) {
        linkChars += n.localName == 'a'
            ? _clean(t).length
            : n.querySelectorAll('a').fold(0, (s, a) => s + _clean(a.text).length);
      }
    }
    if (owner.localName == 'a') linkChars = buffer.length;
    final text = _clean(buffer.toString());
    if (text.isEmpty) return;
    blocks.add(Block(blocks.length, tag, text, owner,
        linkChars.clamp(0, text.length)));
  }
}

List<String> _collectAnchorLabels(Document document) => [
      for (final a in document.querySelectorAll('a[href^="#"]'))
        if ((a.attributes['href'] ?? '').length > 1)
          _clean(a.text).isNotEmpty
              ? _clean(a.text)
              : _clean(a.attributes['title'] ?? ''),
    ];

List<PageLink> _collectLinks(Document document, Uri base) {
  final links = <PageLink>[];
  for (final a in document.querySelectorAll('a[href]')) {
    final href = a.attributes['href']!.trim();
    if (href.isEmpty || href.startsWith('#') || href.startsWith('javascript:')) {
      continue;
    }
    final Uri url;
    try {
      url = base.resolve(href);
    } on FormatException {
      continue;
    }
    if (!url.isScheme('http') && !url.isScheme('https')) continue;
    final labels = [
      _clean(a.text),
      _clean(a.attributes['title'] ?? ''),
      _clean(a.attributes['aria-label'] ?? ''),
    ];
    links.add(PageLink(labels, url, a));
  }
  return links;
}
