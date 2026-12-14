/// The reading screen's text look as one plain value, derived from
/// [Settings]. Display only: nothing here touches sentences, utterances or
/// cached audio (so `Library.audioFormat` stays put).
library;

import 'package:flutter/painting.dart';

import '../reader/custom_fonts.dart';
import '../services/settings.dart';
import 'theme.dart';

/// Side padding for each margin level, and the reading measure (in multiples
/// of the font size) used on windows wider than the measure.
const readerMarginDp = [16.0, 24.0, 48.0, 72.0];
const readerMeasure = [46.0, 38.0, 31.0, 26.0];
const readerMarginNames = ['Narrow', 'Normal', 'Wide', 'Extra wide'];

class ReaderTypography {
  final String family;

  /// True when [family] is an imported font (headings then use it too).
  final bool isCustom;
  final double size;

  /// Multiplier on the default line height.
  final double lineSpacing;

  /// Multiplier on the default gap between paragraphs.
  final double paragraphSpacing;
  final double marginDp;

  /// Widest the text column gets, so lines stay readable on a big window.
  final double maxWidth;
  final TextAlign align;

  const ReaderTypography({
    required this.family,
    this.isCustom = false,
    required this.size,
    required this.lineSpacing,
    required this.paragraphSpacing,
    required this.marginDp,
    required this.maxWidth,
    required this.align,
  });

  /// [fonts] is asked first for `custom:` faces; a face that is deleted,
  /// broken or not yet loaded falls back to the default reading face.
  factory ReaderTypography.from(Settings s, CustomFontStore? fonts) {
    final level = s.readerMargin.clamp(0, 3);
    final custom = fonts?.familyForSetting(s.readerFont);
    return ReaderTypography(
      family: custom ?? readerFamilyFor(s.readerFont),
      isCustom: custom != null,
      size: s.textSize,
      lineSpacing: s.lineSpacing,
      paragraphSpacing: s.paragraphSpacing,
      marginDp: readerMarginDp[level],
      maxWidth: s.textSize * readerMeasure[level],
      align: s.textAlign == 'justify' ? TextAlign.justify : TextAlign.start,
    );
  }

  /// Gap under a paragraph; the heading keeps a little extra.
  double gapAfter(int paragraph) =>
      (paragraph == 0 ? 22.0 : 16.0) * paragraphSpacing;
}
