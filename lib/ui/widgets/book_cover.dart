/// Deterministic generated covers (see assets/covers/README.md).
///
/// Resolution order: a saved [coverFile] (EPUB art, PDF first page) >
/// generated motif + palette > plain colour block with initials.
/// The motif and palette come from hashing the title, so a book keeps
/// its cover forever.
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/app_services.dart';
import '../theme.dart';

/// Stable seed from a title. Same title, same cover.
int coverSeedFor(String title) {
  var h = 7;
  for (final c in title.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return h;
}

/// Gradient + ink, drawn from the cover-brief palettes. Ink is 4.5:1+
/// against the title zone of its own gradient.
class CoverPalette {
  final Color start;
  final Color end;
  final Color ink;

  const CoverPalette(this.start, this.end, this.ink);
}

const _palettes = [
  CoverPalette(Color(0xFF1E1B4B), Color(0xFF6D28D9), Color(0xFFF5F0E1)),
  CoverPalette(Color(0xFF3B1D12), Color(0xFFC2410C), Color(0xFFFDEBD0)),
  CoverPalette(Color(0xFF0F2A1F), Color(0xFF15803D), Color(0xFFEAF7EE)),
  CoverPalette(Color(0xFF0B1D33), Color(0xFF0369A1), Color(0xFFF5E6C8)),
  CoverPalette(Color(0xFF3B0F2E), Color(0xFFBE185D), Color(0xFFFFD9C7)),
  CoverPalette(Color(0xFF111827), Color(0xFF374151), Color(0xFFF5F0E1)),
  CoverPalette(Color(0xFF7C2D12), Color(0xFFF59E0B), Color(0xFFFFF7E6)),
  CoverPalette(Color(0xFF0F2D2D), Color(0xFF0F766E), Color(0xFFF2EFE6)),
  CoverPalette(Color(0xFF2A1038), Color(0xFF7E22CE), Color(0xFFF6EFDD)),
  CoverPalette(Color(0xFFCBD5E1), Color(0xFFF1F5F9), Color(0xFF1E3A8A)),
  CoverPalette(Color(0xFF1A2E05), Color(0xFF4D7C0F), Color(0xFFD9F99D)),
  CoverPalette(Color(0xFF082F49), Color(0xFF0369A1), Color(0xFF67E8F9)),
  CoverPalette(Color(0xFF451A03), Color(0xFFB45309), Color(0xFFFDE047)),
  CoverPalette(Color(0xFF431407), Color(0xFFC2410C), Color(0xFFFDBA74)),
  CoverPalette(Color(0xFF450A0A), Color(0xFFB91C1C), Color(0xFFFECACA)),
  CoverPalette(Color(0xFF0F172A), Color(0xFF334155), Color(0xFFBAE6FD)),
];

CoverPalette coverPaletteFor(String title) =>
    _palettes[coverSeedFor(title) % _palettes.length];

/// Backwards-compatible gradient pair (terracotta-era callers).
List<Color> coverColors(String title) {
  final p = coverPaletteFor(title);
  return [p.start, p.end];
}

final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// The first letter of [title] (a whole Telugu syllable, not half of one).
String coverInitial(String title) {
  for (final ch in title.characters) {
    if (_letter.hasMatch(ch)) return ch.toUpperCase();
  }
  return '♪';
}

enum _Motif { arcs, moonPeaks, orbits, rays, rings, frame, bars }

/// Kind-hinted deterministic motif: web novels get skies and orbits,
/// EPUBs frames and suns, PDFs grids, photo books rings.
_Motif _motifFor(String title, String kind) {
  const web = [_Motif.orbits, _Motif.moonPeaks, _Motif.arcs];
  const epub = [_Motif.frame, _Motif.rays, _Motif.arcs];
  const pdf = [_Motif.bars, _Motif.rings, _Motif.arcs];
  const photos = [_Motif.rings, _Motif.rays, _Motif.moonPeaks];
  final pool = switch (kind) {
    'epub' => epub,
    'pdf' => pdf,
    'photos' => photos,
    _ => web,
  };
  return pool[coverSeedFor(title) % pool.length];
}

/// A generated book cover: 2:3, motif art on top, title in the safe zone
/// below, 2 dp spine hint on the left edge. Pass [coverFile] for a saved
/// real cover (EPUB art); a corrupt file falls back to the generated art.
class BookCover extends StatelessWidget {
  final String title;
  final String kind;
  final double width;

  /// Corner radius. Square (0) for dense grids, rounded for hero spots.
  final double radius;

  /// Height as a multiple of width. 1.5 is the 2:3 book ratio; grids can
  /// go squarer.
  final double aspect;

  /// Saved cover image, or null for generated art.
  final File? coverFile;

  /// Draw the title in the art's safe zone. The grid tile's overlay bar
  /// is separate; both stay on unless titles are switched off in
  /// Settings (the bar hides too, so first-page covers stay clean).
  final bool showTitle;

  const BookCover(
      {super.key,
      required this.title,
      this.kind = 'web',
      this.width = 56,
      this.radius = AppRadius.cover,
      this.aspect = 1.5,
      this.coverFile,
      this.showTitle = true});

  @override
  Widget build(BuildContext context) {
    // Rebuilds when the titles switch flips in Settings.
    return ListenableBuilder(
      listenable: AppServices.instance.settings,
      builder: (context, _) {
        final file = coverFile;
        final height = width * aspect;
        if (file != null) {
          return Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: width * 0.18,
                  offset: Offset(0, width * 0.06),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Image.file(
              file,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  _generated(context, showTitle: showTitle),
            ),
          );
        }
        return _generated(context, showTitle: showTitle);
      },
    );
  }

  Widget _generated(BuildContext context, {required bool showTitle}) {
    final settings = AppServices.instance.settings;
    final titlesOn = showTitle && settings.coverTitles;
    final palette = coverPaletteFor(title);
    final height = width * aspect;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.start, palette.end],
        ),
        boxShadow: [
          BoxShadow(
            color: palette.start.withValues(alpha: 0.35),
            blurRadius: width * 0.18,
            offset: Offset(0, width * 0.06),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Motif art fills the top 60%.
          Positioned.fill(
            bottom: height * 0.4,
            child: CustomPaint(
              painter: _MotifPainter(
                  _motifFor(title, kind), palette.ink.withValues(alpha: 0.85)),
            ),
          ),
          // Spine hint: darker strip on the left edge.
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: Container(width: 2, color: Colors.black.withValues(alpha: 0.25)),
          ),
          // Title in the safe zone (off when titles are hidden in
          // Settings, e.g. for first-page covers with their own titles).
          if (titlesOn)
            Positioned(
            left: width * 0.1,
            right: width * 0.1,
            bottom: height * 0.06,
            top: height * 0.58,
            child: Center(
              child: Text(
                title,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: display(TextStyle(color: palette.ink),
                    size: width * 0.11, height: 1.2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Flat geometric motifs in a single ink colour. When the SVG set from
/// docs/cover-brief.md lands, this painter is replaced by an SVG loader
/// with the same API (motif + palette -> art).
class _MotifPainter extends CustomPainter {
  final _Motif motif;
  final Color ink;

  _MotifPainter(this.motif, this.ink);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, size.width * 0.02)
      ..strokeCap = StrokeCap.round;
    final fill = Paint()
      ..color = ink
      ..style = PaintingStyle.fill;
    final w = size.width;
    final h = size.height;
    switch (motif) {
      case _Motif.arcs:
        for (var i = 0; i < 3; i++) {
          final r = w * (0.25 + i * 0.22);
          canvas.drawArc(Rect.fromCircle(center: Offset(w * 0.5, h * 1.05), radius: r),
              math.pi, math.pi, false, paint);
        }
      case _Motif.moonPeaks:
        canvas.drawCircle(Offset(w * 0.68, h * 0.3), w * 0.14, fill);
        final peaks = Path()
          ..moveTo(0, h)
          ..lineTo(w * 0.25, h * 0.45)
          ..lineTo(w * 0.45, h * 0.75)
          ..lineTo(w * 0.65, h * 0.4)
          ..lineTo(w, h)
          ..close();
        canvas.drawPath(peaks, fill);
      case _Motif.orbits:
        canvas.drawCircle(Offset(w * 0.5, h * 0.45), w * 0.14, fill);
        for (var i = 0; i < 2; i++) {
          canvas.save();
          canvas.translate(w * 0.5, h * 0.45);
          canvas.rotate(-0.4 + i * 0.35);
          canvas.drawOval(
              Rect.fromCenter(center: Offset.zero, width: w * 0.9, height: w * 0.34),
              paint);
          canvas.restore();
        }
      case _Motif.rays:
        canvas.drawCircle(Offset(w * 0.5, h * 0.42), w * 0.13, fill);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          canvas.drawLine(
            Offset(w * 0.5 + math.cos(a) * w * 0.22, h * 0.42 + math.sin(a) * w * 0.22),
            Offset(w * 0.5 + math.cos(a) * w * 0.34, h * 0.42 + math.sin(a) * w * 0.34),
            paint,
          );
        }
      case _Motif.rings:
        for (var i = 0; i < 3; i++) {
          canvas.drawCircle(
              Offset(w * 0.5, h * 0.45), w * (0.12 + i * 0.11), paint);
        }
      case _Motif.frame:
        final r = Radius.circular(w * 0.06);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(w * 0.14, h * 0.1, w * 0.72, h * 0.75), r),
            paint);
      case _Motif.bars:
        for (var i = 0; i < 4; i++) {
          final bh = h * (0.2 + 0.15 * ((i * 37) % 3));
          canvas.drawRect(
              Rect.fromLTWH(w * (0.16 + i * 0.18), h * 0.8 - bh, w * 0.1, bh),
              fill);
        }
    }
  }

  @override
  bool shouldRepaint(_MotifPainter old) =>
      old.motif != motif || old.ink != ink;
}
