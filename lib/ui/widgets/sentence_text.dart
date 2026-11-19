/// One paragraph of chapter text with sentence-level highlighting:
/// the spoken sentence gets the amber wash + 3 dp left bar, already-read
/// sentences dim, upcoming stay full. Extracted per paragraph so only the
/// paragraphs around the spoken sentence rebuild.
library;

import 'package:flutter/material.dart';

import '../../reader/utterances.dart';
import '../../text/sentences.dart';
import '../theme.dart';

class SentenceParagraph extends StatelessWidget {
  final Paragraph paragraph;
  final int paragraphIndex;
  final int Function(int sentenceIndex) utteranceOf;
  final int currentUtterance;
  final TextStyle base;
  final TextStyle heading;
  final bool isHeading;
  final VoidCallback onTap;

  const SentenceParagraph({
    super.key,
    required this.paragraph,
    required this.paragraphIndex,
    required this.utteranceOf,
    required this.currentUtterance,
    required this.base,
    required this.heading,
    required this.isHeading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final extra = Theme.of(context).extension<AppColors>()!;
    final spans = <TextSpan>[];
    for (var si = 0; si < paragraph.sentences.length; si++) {
      final u = utteranceOf(si);
      final TextStyle? style;
      if (u == currentUtterance) {
        style = TextStyle(backgroundColor: extra.highlight);
      } else if (u < currentUtterance) {
        style = TextStyle(color: extra.readDim);
      } else {
        style = null;
      }
      spans.add(TextSpan(text: '${paragraph.sentences[si]} ', style: style));
    }
    final isCurrent = _containsCurrent();
    // Raster cache: the whole chapter rebuilds on every sentence tick, but
    // each paragraph keeps its own layer so only the spoken one repaints.
    return RepaintBoundary(
      child: Container(
        decoration: isCurrent
            ? BoxDecoration(
                border: Border(
                    left: BorderSide(color: extra.highlightBar, width: 3)),
              )
            : null,
        padding: isCurrent ? const EdgeInsets.only(left: 9) : null,
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Text.rich(
            TextSpan(style: isHeading ? heading : base, children: spans),
          ),
        ),
      ),
    );
  }

  bool _containsCurrent() {
    for (var si = 0; si < paragraph.sentences.length; si++) {
      if (utteranceOf(si) == currentUtterance) return true;
    }
    return false;
  }
}
