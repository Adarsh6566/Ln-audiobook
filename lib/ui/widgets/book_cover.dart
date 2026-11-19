/// Deterministic generated covers (see assets/covers/README.md).
///
/// Resolution order: a saved [coverFile] (EPUB art, PDF first page) >
/// generated motif + palette > plain colour block with initials.
/// The family, motif and palette come from the saved cover fields (or,
/// until those land, from hashing the title), so a book keeps its cover
/// forever.
///
/// Palette rules (cover brief): six families, muted saturation, no UI
/// violet (#A78BFA family) or UI amber (#F5B84B) as a dominant cover
/// colour. Every palette's [CoverPalette.ink] is 4.5:1+ against the
/// lower gradient stop (the title/monogram zone); see
/// test/cover_contrast_test.dart.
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

/// Gradient + accents + ink, drawn from the cover-brief palette families.
/// [start] is the top stop, [end] the lower stop (behind the title zone);
/// [ink] is 4.5:1+ against [end] on every palette in [coverPalettes].
class CoverPalette {
  final Color start;
  final Color end;
  final Color ink;

  /// Secondary art colours (motif fills, orbit lines). Never dominant.
  final Color accent1;
  final Color accent2;

  /// Owning family: bookbinder, inkmist, dusk, paper, lens, regional.
  final String family;

  /// Display name from the brief (e.g. 'Oxblood'). Debug use only.
  final String name;

  /// True when the background is light and [ink] is dark.
  final bool light;

  const CoverPalette(
    this.start,
    this.end,
    this.ink, {
    required this.accent1,
    required this.accent2,
    required this.family,
    this.name = '',
    this.light = false,
  });
}

/// Every generated-cover palette, grouped into families below. Keep ink
/// vs [CoverPalette.end] at 4.5:1+ (the contrast test enforces this).
const coverPalettes = [
  // bookbinder (EPUB/classics): cloth bindings, gilt accents.
  CoverPalette(Color(0xFF3A1218), Color(0xFF5E1F2B), Color(0xFFF6EBD4),
      accent1: Color(0xFFC8A15A),
      accent2: Color(0xFFE8D8B0),
      family: 'bookbinder',
      name: 'Oxblood'),
  CoverPalette(Color(0xFF10281F), Color(0xFF1F4A38), Color(0xFFF1EAD6),
      accent1: Color(0xFFC9B27C),
      accent2: Color(0xFF8FB59B),
      family: 'bookbinder',
      name: 'Bottle green'),
  CoverPalette(Color(0xFF101D33), Color(0xFF1E3A5F), Color(0xFFF3EEE2),
      accent1: Color(0xFFD4B483),
      accent2: Color(0xFF7FA3C7),
      family: 'bookbinder',
      name: 'Navy cloth'),
  CoverPalette(Color(0xFF3B2514), Color(0xFF6B4423), Color(0xFFFAF0DC),
      accent1: Color(0xFFE3C48E),
      accent2: Color(0xFFB9855A),
      family: 'bookbinder',
      name: 'Tobacco'),
  // inkmist (web novels): misty darks, mineral accents.
  CoverPalette(Color(0xFF1C2B2A), Color(0xFF3C5A56), Color(0xFFEEF5F1),
      accent1: Color(0xFFBFD8CF),
      accent2: Color(0xFF8FB5A9),
      family: 'inkmist',
      name: 'Celadon'),
  CoverPalette(Color(0xFF1A1A1F), Color(0xFF2E2E36), Color(0xFFF4EFE3),
      accent1: Color(0xFFC8472F),
      accent2: Color(0xFFE9E2D0),
      family: 'inkmist',
      name: 'Cinnabar'),
  CoverPalette(Color(0xFFE6EEE5), Color(0xFFC9DAC8), Color(0xFF1C3A31),
      accent1: Color(0xFF2F5D4E),
      accent2: Color(0xFF6B9A86),
      family: 'inkmist',
      name: 'Pale jade',
      light: true),
  CoverPalette(Color(0xFF1F2933), Color(0xFF3E4C59), Color(0xFFF0F4F8),
      accent1: Color(0xFF9FB3C8),
      accent2: Color(0xFFD9E2EC),
      family: 'inkmist',
      name: 'Storm slate'),
  // dusk: saturated-hour gradients, still muted.
  CoverPalette(Color(0xFF3D1F2E), Color(0xFFA24A4A), Color(0xFFFFF4E8),
      accent1: Color(0xFFF7B58C),
      accent2: Color(0xFFFBE3C9),
      family: 'dusk',
      name: 'Peach dusk'),
  CoverPalette(Color(0xFF07242B), Color(0xFF0E5A66), Color(0xFFE8FBF7),
      accent1: Color(0xFF6FE3D1),
      accent2: Color(0xFFFF8F73),
      family: 'dusk',
      name: 'Teal circuit'),
  CoverPalette(Color(0xFF0B1530), Color(0xFF1B2F6B), Color(0xFFF4F1DE),
      accent1: Color(0xFF8FB8FF),
      accent2: Color(0xFFF4F1DE),
      family: 'dusk',
      name: 'Orbit blue'),
  CoverPalette(Color(0xFFFBE5D6), Color(0xFFF6C6B4), Color(0xFF3A1F1A),
      accent1: Color(0xFFD9574A),
      accent2: Color(0xFF3B6E8F),
      family: 'dusk',
      name: 'Sorbet',
      light: true),
  // paper (documents/PDF): stationery tones, document motifs only.
  CoverPalette(Color(0xFFE9DDBF), Color(0xFFD8C79B), Color(0xFF2B2112),
      accent1: Color(0xFF8A5A2B),
      accent2: Color(0xFF3F5F7A),
      family: 'paper',
      name: 'Manila',
      light: true),
  CoverPalette(Color(0xFF14304F), Color(0xFF1E4A78), Color(0xFFF2F7FB),
      accent1: Color(0xFFBFD9F2),
      accent2: Color(0xFFF2F7FB),
      family: 'paper',
      name: 'Blueprint'),
  CoverPalette(Color(0xFF202124), Color(0xFF3A3D42), Color(0xFFF5F6F7),
      accent1: Color(0xFFB7BDC6),
      accent2: Color(0xFFE8EAED),
      family: 'paper',
      name: 'Graphite'),
  CoverPalette(Color(0xFFF2EEE4), Color(0xFFE3DCCB), Color(0xFF232B36),
      accent1: Color(0xFF2F3B4A),
      accent2: Color(0xFFA0553A),
      family: 'paper',
      name: 'Typewriter',
      light: true),
  // lens (photo books): single deep-slate palette, camera-ring motifs.
  CoverPalette(Color(0xFF1D2A33), Color(0xFF44606F), Color(0xFFF3F7F8),
      accent1: Color(0xFFE7C8A0),
      accent2: Color(0xFF9ECAD6),
      family: 'lens',
      name: 'Viewfinder'),
  // regional (Telugu): festive deep grounds, marigold accents.
  CoverPalette(Color(0xFF16204A), Color(0xFF2B3A7A), Color(0xFFFBF3DC),
      accent1: Color(0xFFE0A82E),
      accent2: Color(0xFFF6E3B0),
      family: 'regional',
      name: 'Kakatiya blue'),
  CoverPalette(Color(0xFF5A1620), Color(0xFF8E2A35), Color(0xFFFFF3DF),
      accent1: Color(0xFFF3DFB8),
      accent2: Color(0xFFE8A15A),
      family: 'regional',
      name: 'Kumkuma red'),
  CoverPalette(Color(0xFF14301F), Color(0xFF2C5F3B), Color(0xFFF7F3DC),
      accent1: Color(0xFFD8E6A8),
      accent2: Color(0xFFF0E4B8),
      family: 'regional',
      name: 'Mango leaf'),
];

/// Family names in [coverPalettes] order of first appearance.
const coverFamilies = [
  'bookbinder',
  'inkmist',
  'dusk',
  'paper',
  'lens',
  'regional'
];

/// Palettes of one family, in table order. Unknown families fall back to
/// the web-novel family so callers never crash on a stale saved value.
List<CoverPalette> coverPalettesForFamily(String family) {
  final pool = coverPalettes.where((p) => p.family == family).toList();
  if (pool.isNotEmpty) return pool;
  return coverPalettes.where((p) => p.family == 'inkmist').toList();
}

final _telugu = RegExp(r'[\u0C00-\u0C7F]');

/// Resolve the cover family: an explicit saved value wins (when it names
/// a real family), Telugu-script titles get the regional family, and
/// everything else is inferred from the book kind exactly as before
/// (epub -> bookbinder, pdf -> paper, photos -> lens, web -> inkmist).
/// The `dusk` family only comes from a saved value; it has no kind.
String coverFamilyFor({String? family, String kind = 'web', String title = ''}) {
  if (family != null &&
      family.isNotEmpty &&
      coverPalettes.any((p) => p.family == family)) {
    return family;
  }
  if (_telugu.hasMatch(title)) return 'regional';
  return switch (kind) {
    'epub' => 'bookbinder',
    'pdf' => 'paper',
    'photos' => 'lens',
    _ => 'inkmist',
  };
}

/// Deterministic palette: the seed picks an index inside the resolved
/// family's pool. The single-argument form keeps the old behaviour for
/// existing callers (kind inferred as 'web').
CoverPalette coverPaletteFor(String title,
    {String? family, int? seed, String kind = 'web'}) {
  final s = seed ?? coverSeedFor(title);
  final pool = coverPalettesForFamily(
      coverFamilyFor(family: family, kind: kind, title: title));
  return pool[s % pool.length];
}

/// Backwards-compatible gradient pair (terracotta-era callers).
List<Color> coverColors(String title,
    {String? family, int? seed, String kind = 'web'}) {
  final p = coverPaletteFor(title, family: family, seed: seed, kind: kind);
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

enum _Motif {
  arcs,
  moonPeaks,
  orbits,
  rays,
  rings,
  frame,
  bars,
  // Document motifs: only ever picked for the paper family, so fantasy
  // art can never land on a document cover.
  pageFold,
  ruledLines,
  ribbon,
}

/// Family-hinted deterministic motif. Paper gets document motifs (folded
/// page corner, ruled lines, bars, ribbon bookmark); photo books get
/// rings and skies; bound books get frames and suns; the rest get skies
/// and orbits. The index is seed % pool.length, so a book's motif is
/// fixed for a given family + seed.
_Motif _motifFor({required int seed, required String family}) {
  const paper = [_Motif.pageFold, _Motif.ruledLines, _Motif.bars, _Motif.ribbon];
  const lens = [_Motif.rings, _Motif.rays, _Motif.moonPeaks];
  const bookbinder = [_Motif.frame, _Motif.rays, _Motif.arcs];
  const art = [
    _Motif.orbits,
    _Motif.moonPeaks,
    _Motif.arcs,
    _Motif.rays,
    _Motif.rings,
    _Motif.frame,
  ];
  final pool = switch (family) {
    'paper' => paper,
    'lens' => lens,
    'bookbinder' => bookbinder,
    _ => art,
  };
  return pool[seed % pool.length];
}

/// A generated book cover: 2:3, motif art on top, title in the safe zone
/// below, 2 dp spine hint on the left edge. Pass [coverFile] for a saved
/// real cover (EPUB art); a corrupt file falls back to the generated art.
///
/// Pass [coverFamily]/[coverSeed] through from the book's saved cover
/// fields when they exist (both nullable so this analyzes clean while
/// those fields land in parallel); otherwise both are inferred from
/// [kind] and [title] exactly as before.
class BookCover extends StatelessWidget {
  final String title;
  final String kind;
  final double width;

  /// Saved cover family (Book.coverFamily). Null/unknown falls back to
  /// kind + title inference.
  final String? coverFamily;

  /// Saved cover seed (Book.coverSeed). Null falls back to the title hash.
  final int? coverSeed;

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
  ///
  /// When the title is hidden ([showTitle] false, or titles off in
  /// Settings), a LARGE monogram ([coverInitial], ink at 90%) is drawn
  /// instead of tiny text: list rows and the mini-player pass false,
  /// grid/hero pass true. Generated art is never blank and never carries
  /// tiny unreadable text.
  final bool showTitle;

  const BookCover(
      {super.key,
      required this.title,
      this.kind = 'web',
      this.width = 56,
      this.coverFamily,
      this.coverSeed,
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
    final seed = coverSeed ?? coverSeedFor(title);
    final family =
        coverFamilyFor(family: coverFamily, kind: kind, title: title);
    final palette =
        coverPaletteFor(title, family: family, seed: seed, kind: kind);
    final motif = _motifFor(seed: seed, family: family);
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
          if (!titlesOn)
            // Monogram composition: the art goes full-bleed and quiet so
            // the big initial sits cleanly in the middle instead of
            // colliding with a half-height motif.
            Positioned.fill(
              child: Opacity(
                opacity: 0.45,
                child: _vectorArt(motif, seed) ??
                    CustomPaint(painter: _MotifPainter(motif, palette)),
              ),
            )
          else
            // Motif art fills the top 60%; the title zone stays calm.
            Positioned.fill(
              bottom: height * 0.4,
              child: _vectorArt(motif, seed) ??
                  CustomPaint(painter: _MotifPainter(motif, palette)),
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
          // Monogram fallback: when the title is hidden the art would be
          // a blank gradient, so draw the initial LARGE (ink at 90%)
          // instead of shrinking the title into tiny unreadable text.
          if (!titlesOn)
            Positioned.fill(
              child: Center(
                child: Text(
                  coverInitial(title),
                  textAlign: TextAlign.center,
                  style: display(
                      TextStyle(
                          color: palette.ink.withValues(alpha: 0.9)),
                      size: width * 0.52, height: 1.0),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Vector-art seam (flutter_svg belongs to another worker: do NOT import
/// it here and do NOT bundle hand-made SVGs).
///
/// When the artist delivers, each motif gets files at
/// `assets/covers/cover_<motif>_<variant>.svg` where `<motif>` is the
/// [_Motif] name (e.g. `pageFold`, `moonPeaks`) and `<variant>` is
/// `seed % 2`. Every SVG uses viewBox `0 0 400 600` and takes exactly
/// four fills in this order: bg1 (gradient top), bg2 (gradient bottom),
/// accent1, accent2. Loading lands here: return the SvgPicture for a
/// known asset, null while the set is incomplete (the painter below is
/// the fallback). Registration of the files in pubspec.yaml ships with
/// the art, not with this stub.
Widget? _vectorArt(_Motif motif, int seed) {
  // Artist delivery is pending; the painter below draws until then.
  // ignore: avoid_returning_null, prefer_null_aware_method_calls
  return null;
}

/// Flat geometric motifs in the palette's ink + accents. When the SVG set
/// above lands, this painter stays as the offline fallback (it needs no
/// assets and never fails).
class _MotifPainter extends CustomPainter {
  final _Motif motif;
  final CoverPalette palette;

  _MotifPainter(this.motif, this.palette);

  @override
  void paint(Canvas canvas, Size size) {
    final ink = palette.ink;
    final paint = Paint()
      ..color = ink.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, size.width * 0.02)
      ..strokeCap = StrokeCap.round;
    final fill = Paint()
      ..color = ink.withValues(alpha: 0.85)
      ..style = PaintingStyle.fill;
    final accent = Paint()
      ..color = palette.accent1.withValues(alpha: 0.9)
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
        canvas.drawCircle(Offset(w * 0.68, h * 0.3), w * 0.14, accent);
        final peaks = Path()
          ..moveTo(0, h)
          ..lineTo(w * 0.25, h * 0.45)
          ..lineTo(w * 0.45, h * 0.75)
          ..lineTo(w * 0.65, h * 0.4)
          ..lineTo(w, h)
          ..close();
        canvas.drawPath(peaks, fill);
      case _Motif.orbits:
        canvas.drawCircle(Offset(w * 0.5, h * 0.45), w * 0.14, accent);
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
        canvas.drawCircle(Offset(w * 0.5, h * 0.42), w * 0.13, accent);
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
        canvas.drawCircle(Offset(w * 0.5, h * 0.32), w * 0.09, accent);
      case _Motif.bars:
        for (var i = 0; i < 4; i++) {
          final bh = h * (0.2 + 0.15 * ((i * 37) % 3));
          canvas.drawRect(
              Rect.fromLTWH(w * (0.16 + i * 0.18), h * 0.8 - bh, w * 0.1, bh),
              fill);
        }
      case _Motif.pageFold:
        // A sheet with its top-right corner folded over: page outline in
        // ink, the fold triangle in accent1.
        final page = Path()
          ..moveTo(w * 0.22, h * 0.12)
          ..lineTo(w * 0.62, h * 0.12)
          ..lineTo(w * 0.78, h * 0.28)
          ..lineTo(w * 0.78, h * 0.88)
          ..lineTo(w * 0.22, h * 0.88)
          ..close();
        canvas.drawPath(page, paint..style = PaintingStyle.stroke);
        final fold = Path()
          ..moveTo(w * 0.62, h * 0.12)
          ..lineTo(w * 0.78, h * 0.28)
          ..lineTo(w * 0.62, h * 0.28)
          ..close();
        canvas.drawPath(fold, accent);
      case _Motif.ruledLines:
        // Ruled index-card lines with a red margin rule.
        for (var i = 0; i < 5; i++) {
          final y = h * (0.2 + i * 0.15);
          canvas.drawLine(Offset(w * 0.18, y), Offset(w * 0.82, y), paint);
        }
        canvas.drawLine(Offset(w * 0.3, h * 0.1), Offset(w * 0.3, h * 0.9),
            Paint()..color = palette.accent1.withValues(alpha: 0.9));
      case _Motif.ribbon:
        // A ribbon bookmark: hanging band in accent1, notched tail.
        final ribbon = Path()
          ..moveTo(w * 0.4, h * 0.05)
          ..lineTo(w * 0.6, h * 0.05)
          ..lineTo(w * 0.6, h * 0.85)
          ..lineTo(w * 0.5, h * 0.72)
          ..lineTo(w * 0.4, h * 0.85)
          ..close();
        canvas.drawPath(ribbon, accent);
        canvas.drawLine(
            Offset(w * 0.5, h * 0.05), Offset(w * 0.5, h * 0.6), paint);
    }
  }

  @override
  bool shouldRepaint(_MotifPainter old) =>
      old.motif != motif || old.palette != palette;
}
