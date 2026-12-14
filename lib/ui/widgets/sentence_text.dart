/// One paragraph of chapter text with sentence-level highlighting:
/// the spoken sentence gets a strength-scaled wash plus a muted neutral
/// 2 dp rule (never the old amber bar), already-read sentences dim,
/// upcoming stay full. Extracted per paragraph so only the paragraphs
/// around the spoken sentence rebuild.
library;

import 'package:flutter/material.dart';

import '../../services/app_services.dart';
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
  final TextAlign textAlign;

  /// Overrides the saved highlight strength (tests, previews).
  final double? highlightStrength;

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
    this.textAlign = TextAlign.start,
    this.highlightStrength,
  });

  @override
  Widget build(BuildContext context) {
    final extra = Theme.of(context).extension<AppColors>()!;
    // Display-only: the wash alpha is 0.24 times the reader highlight
    // setting (0.5–1.5), read here and never written.
    final strength = highlightStrength ??
        AppServices.instance.settings.highlightStrength;
    final wash =
        extra.highlight.withValues(alpha: (0.24 * strength).clamp(0.0, 1.0));
    final spans = <TextSpan>[];
    for (var si = 0; si < paragraph.sentences.length; si++) {
      final u = utteranceOf(si);
      final TextStyle? style;
      if (u == currentUtterance) {
        style = TextStyle(backgroundColor: wash);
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
    // Choice: a muted neutral 2 dp rule marks the current paragraph instead
    // of the old amber bar — place without shouting.
    return RepaintBoundary(
      child: Container(
        decoration: isCurrent
            ? BoxDecoration(
                border: Border(
                    left: BorderSide(color: extra.textMuted, width: 2)),
              )
            : null,
        padding: isCurrent ? const EdgeInsets.only(left: 10) : null,
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Text.rich(
            TextSpan(style: isHeading ? heading : base, children: spans),
            textAlign: isHeading ? TextAlign.start : textAlign,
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
