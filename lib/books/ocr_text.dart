/// Turns text read from photos of book pages into paragraphs fit for
/// listening. On-device OCR returns lines with their position on the page;
/// this rebuilds paragraphs from the gaps and indents between them, joins
/// words hyphenated across lines, and stitches a sentence that runs over
/// from one page onto the next. Pure text in, text out, so it is easy to test.
library;

import '../web/chapter_splitter.dart';

/// One line of text as OCR found it, with its box on the page (pixels).
class OcrLine {
  final String text;
  final double left, top, right, bottom;

  const OcrLine(this.text, this.left, this.top, this.right, this.bottom);

  double get height => bottom - top;
}

final _endsSentence = RegExp(r'''[.!?…:;"”’'»)\]।|]$''');
final _hyphenEnd = RegExp(r'[\p{L}]-$', unicode: true);
final _startsLower = RegExp(r'^\p{Ll}', unicode: true);

/// The middle value (the lower one of the two middles for an even count).
double _median(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  return s[(s.length - 1) ~/ 2];
}

/// Rebuilds the paragraphs of one page from its OCR lines.
///
/// A new paragraph starts where the gap above a line is clearly bigger than
/// the usual line spacing, where a line is indented past the left margin,
/// or after a line that ends a sentence well short of the right margin.
List<String> paragraphsFromLines(List<OcrLine> lines) {
  final rows = [
    for (final l in lines)
      if (l.text.trim().isNotEmpty) l,
  ]..sort((a, b) => a.top.compareTo(b.top));
  if (rows.isEmpty) return const [];

  final lineHeight = _median([for (final l in rows) l.height]);
  final gaps = [
    for (var i = 1; i < rows.length; i++) rows[i].top - rows[i - 1].bottom,
  ];
  final usualGap = _median([for (final g in gaps) if (g > 0) g]);
  final margin = _median([for (final l in rows) l.left]);
  // Full lines reach the right margin; short ones (paragraph ends) don't.
  final rightEdge = rows.map((l) => l.right).reduce((a, b) => a > b ? a : b);
  final width = rightEdge - margin;

  final paragraphs = <String>[];
  var current = StringBuffer();
  for (var i = 0; i < rows.length; i++) {
    final line = rows[i].text.trim();
    if (i > 0) {
      final prev = rows[i - 1];
      final gap = rows[i].top - prev.bottom;
      final bigGap = gap > usualGap + lineHeight * 0.6;
      final indented = rows[i].left - margin > lineHeight * 1.2;
      final shortEnd = width > 0 &&
          rightEdge - prev.right > width * 0.15 &&
          _endsSentence.hasMatch(prev.text.trim());
      if (bigGap || indented || shortEnd) {
        paragraphs.add(current.toString());
        current = StringBuffer();
      }
    }
    _append(current, line);
  }
  paragraphs.add(current.toString());
  return [for (final p in paragraphs) if (p.trim().isNotEmpty) p.trim()];
}

/// Adds [line] to the paragraph in [buf], undoing a hyphen that split a
/// word across lines ("some-" + "thing" → "something").
void _append(StringBuffer buf, String line) {
  if (buf.isEmpty) {
    buf.write(line);
    return;
  }
  final text = buf.toString();
  if (_hyphenEnd.hasMatch(text) && _startsLower.hasMatch(line)) {
    buf
      ..clear()
      ..write(text.substring(0, text.length - 1))
      ..write(line);
  } else {
    buf
      ..write(' ')
      ..write(line);
  }
}

/// Joins the paragraphs of consecutive pages into one text: page numbers
/// and running headers are dropped, and a paragraph cut off at the bottom
/// of a page (no closing punctuation) carries on into the next page's first.
List<String> joinPages(List<List<String>> pages) {
  final out = <String>[];
  var openEnded = false;
  for (final page in pages) {
    final paras = cleanNoise(page);
    for (final (i, p) in paras.indexed) {
      if (i == 0 && openEnded && out.isNotEmpty && !isChapterHeading(p)) {
        final buf = StringBuffer(out.removeLast());
        _append(buf, p);
        out.add(buf.toString());
      } else {
        out.add(p);
      }
    }
    openEnded = out.isNotEmpty &&
        !_endsSentence.hasMatch(out.last) &&
        !isChapterHeading(out.last);
  }
  return out;
}

/// Splits pasted or edited text into paragraphs at blank lines; single line
/// breaks inside a paragraph become spaces.
List<String> paragraphsFromText(String text) => [
      for (final block in text.split(RegExp(r'\n\s*\n')))
        if (block.trim().isNotEmpty)
          block.trim().split(RegExp(r'\s*\n\s*')).join(' '),
    ];
