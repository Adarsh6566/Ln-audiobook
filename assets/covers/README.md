# assets/covers: generated-cover system

Art direction lives in `docs/covers_brief.md` (which supersedes the old
`docs/cover-brief.md`); this file is the engineering contract.

## Status
Vector art from the brief is not bundled yet; `BookCover` draws the same
system in code. EPUB embedded art IS plumbed (saved at import to
`<library>/covers/`, shown via `Book.cover`). PDF first-page rendering is
not built (needs a PDFium plugin; the `Book.cover` path it would use is
ready). First-photo covers for photo books are open.

## Resolution order (BookCover widget)
1. Real cover: EPUB cover image, Standard Ebooks/Gutenberg cover URL,
   first photo for photo books (cached to disk).
2. Persisted seed: `Book.coverSeed` / `Book.coverFamily` when present —
   a book keeps its assigned cover forever across rename/reimport.
3. Generated cover: deterministic motif + palette from the brief
   (kind → family first, then shelf-aware least-used, hash tie-break).
4. Plain colour block with initials (only if 1–3 fail).

## Determinism + shelf-aware assignment
- Family is chosen by book kind first (PDF/docs → DOCUMENTS, never
  fantasy; classics → Classic; Telugu → Regional; photo books → Photos;
  else genre triggers; fallback arcs only when nothing fits).
- Within the family, pick the least-used (motif, palette) pair currently
  on the shelf; break ties with `hash(book.id or title)`. This keeps
  neighbours distinct, unlike pure hash-mod.
- Persist the result in optional `coverSeed` / `coverFamily` fields on
  Book (defaults derived from id; backward compatible — old shelves
  without them still load). Rename / Change-cover writes a new seed
  without breaking `Book.fromJson`.

## Title overlay
- Titles are NEVER baked into art: Flutter draws them over the safe zone
  (`x 40-360, y 360-540` bottom or `y 60-200` top), Fraunces with
  Noto Sans Telugu fallback, auto-shrink (FittedBox, max 4 lines).
- Large tiles: full title text over the safe zone. Small tiles (grid /
  dense list): monogram/initials only, no full title.
- Left-edge spine hint: 2 dp darker strip, drawn in code, never in the
  SVG.

## Recolour convention (when SVGs land)
File names `cover_<motif>_<variant>.svg` (`top`/`bottom`). Recolourables
use only `fill="#BG1"`, `"#BG2"`, `"#ACCENT1"`, `"#ACCENT2"`; the loader
replaces those strings with the assigned palette hexes before rendering.
Gradients may reference the same four stops. Keep a fixed-hex copy only
where exact contrast matters (light-ground variants).

## Performance
- Rasterise SVG covers at display size only (never full 400x600 into a
  48 dp thumb) — decode at the tile's physical pixels.
- Covers go through the image cache; the shelf must scroll at 60 fps
  with 200 books. No SVG parsing per frame — parse once per
  (motif, palette), cache the picture.
- Precache the first visible screen of covers on shelf open; lazily
  decode the rest during scroll idle.

## Follow-up (not shipped)
- Paper-grain overlay: subtle in-code grain pass over generated covers.
  No PNG texture is shipped — keep this procedural when built.
