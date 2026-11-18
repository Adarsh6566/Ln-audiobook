import 'package:flutter/material.dart';

import 'theme.dart';

// Jewel tones, each a deep colour fading to a lighter one.
const _palettes = [
  [Color(0xFF8C3B2E), Color(0xFFD98E4A)], // terracotta to saffron
  [Color(0xFF1F4E5F), Color(0xFF4FA3A5)], // deep teal
  [Color(0xFF3B2F72), Color(0xFF8C7AE6)], // indigo
  [Color(0xFF2F5D3A), Color(0xFFA8C96B)], // leaf green
  [Color(0xFF7A1F4B), Color(0xFFE0709A)], // magenta
  [Color(0xFF4A3F33), Color(0xFFC2A67A)], // sandstone
];

/// The colours of the cover for [title]: the same title always gets the
/// same pair, so a book is recognisable at a glance.
List<Color> coverColors(String title) {
  final hash = title.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0x7fffffff);
  return _palettes[hash % _palettes.length];
}

final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// The first letter of [title] (a whole Telugu syllable, not half of one).
String coverInitial(String title) {
  for (final ch in title.characters) {
    if (_letter.hasMatch(ch)) return ch.toUpperCase();
  }
  return '♪';
}

/// A generated book cover: gradient, the title's first letter, and a thin
/// frame, so a library of web novels still looks like a shelf of books.
class BookCover extends StatelessWidget {
  final String title;
  final double width;

  const BookCover({super.key, required this.title, this.width = 56});

  @override
  Widget build(BuildContext context) {
    final colors = coverColors(title);
    final height = width * 1.35;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.14),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.first.withValues(alpha: 0.35),
            blurRadius: width * 0.18,
            offset: Offset(0, width * 0.06),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(width * 0.07),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(width * 0.09),
            border: Border.all(
                color: Colors.white.withValues(alpha: 0.35), width: 1),
          ),
          child: Center(
            child: Text(
              coverInitial(title),
              style: serif(const TextStyle(color: Colors.white),
                  weight: FontWeight.w700, size: width * 0.5, height: 1),
            ),
          ),
        ),
      ),
    );
  }
}
