/// SVG sanitiser for cover-set packs (Section 10.3 rule 4). Element and
/// attribute allowlists: anything not listed is dropped, so the output can
/// only draw shapes. No scripts, no foreignObject, no `<image>`, no external
/// references, no url() other than a local gradient id, no event handlers.
library;

import 'package:xml/xml.dart';

import 'limits.dart';
import 'pack_error.dart';

const Set<String> _elements = {
  'svg', 'g', 'defs', 'path', 'rect', 'circle', 'ellipse', 'line',
  'polyline', 'polygon', 'linearGradient', 'radialGradient', 'stop',
};

const Set<String> _attributes = {
  'xmlns', 'version', 'viewBox', 'preserveAspectRatio', 'id', 'd', 'x', 'y',
  'width', 'height', 'rx', 'ry', 'cx', 'cy', 'r', 'x1', 'y1', 'x2', 'y2',
  'fx', 'fy', 'points', 'transform', 'fill', 'fill-opacity', 'fill-rule',
  'stroke', 'stroke-width', 'stroke-opacity', 'stroke-linecap',
  'stroke-linejoin', 'stroke-miterlimit', 'stroke-dasharray', 'opacity',
  'clip-rule', 'offset', 'stop-color', 'stop-opacity', 'gradientUnits',
  'gradientTransform', 'spreadMethod', 'style', 'href', 'xlink:href',
  'xmlns:xlink',
};

final RegExp _localUrl = RegExp(r'^url\(\s*#[A-Za-z0-9_-]+\s*\)$');
final RegExp _localHref = RegExp(r'^#[A-Za-z0-9_-]+$');

class SanitizedSvg {
  SanitizedSvg(this.svg, this.removed);

  final String svg;

  /// Human-readable list of what was stripped (for the pack summary).
  final List<String> removed;
}

SanitizedSvg sanitizeSvg(String source) {
  if (source.length > maxSvgBytes) {
    throw PackException(PackFailure.tooLarge,
        'An SVG in this pack is larger than ${maxSvgBytes ~/ 1024} KB.');
  }
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(source);
  } on XmlException {
    throw PackException(PackFailure.unsafeSvg, 'An SVG in this pack is not valid.');
  }
  // A DOCTYPE is the only way to declare entities (billion-laughs); refuse.
  if (doc.doctypeElement != null) {
    throw PackException(PackFailure.unsafeSvg,
        'An SVG in this pack declares a DOCTYPE, which is not allowed.');
  }
  final root = doc.rootElement;
  if (root.name.qualified != 'svg') {
    throw PackException(
        PackFailure.unsafeSvg, 'An SVG in this pack does not start with <svg>.');
  }
  final removed = <String>[];
  _clean(root, removed);
  // Drop anything outside the root (comments, processing instructions).
  doc.children.removeWhere((n) => n is! XmlElement && n is! XmlDeclaration);
  final out = root.toXmlString();
  return SanitizedSvg(out, removed);
}

void _clean(XmlElement el, List<String> removed) {
  for (final child in List<XmlNode>.of(el.children)) {
    if (child is XmlElement) {
      if (!_elements.contains(child.name.qualified)) {
        removed.add('element <${child.name.qualified}>');
        child.remove();
      } else {
        _clean(child, removed);
      }
    } else if (child is XmlText) {
      // None of the allowed elements carries text.
      child.remove();
    } else {
      child.remove(); // comments, CDATA, processing instructions
    }
  }
  for (final attr in List<XmlAttribute>.of(el.attributes)) {
    if (!_attributeOk(attr.name.qualified, attr.value)) {
      removed.add('attribute ${attr.name.qualified}');
      attr.remove();
    }
  }
}

bool _attributeOk(String name, String value) {
  if (!_attributes.contains(name)) return false; // incl. every on* handler
  final v = value.trim();
  final lower = v.toLowerCase();
  if (name == 'href' || name == 'xlink:href') return _localHref.hasMatch(v);
  if (name == 'xmlns') return v == 'http://www.w3.org/2000/svg';
  if (name == 'xmlns:xlink') return v == 'http://www.w3.org/1999/xlink';
  if (name == 'style') {
    return !lower.contains('url(') &&
        !lower.contains('@') &&
        !lower.contains('expression') &&
        !lower.contains('javascript') &&
        !lower.contains('\\');
  }
  if (lower.contains('url(')) return _localUrl.hasMatch(v);
  if (lower.contains('javascript:') || lower.contains('data:')) return false;
  return true;
}
