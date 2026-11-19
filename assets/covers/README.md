# assets/covers: generated-cover system

## Status
Vector art from `docs/cover-brief.md` is not bundled yet; `BookCover`
draws the same system in code. EPUB embedded art IS plumbed (saved at
import to `<library>/covers/`, shown via `Book.cover`). PDF first-page
rendering is not built (needs a PDFium plugin; the `Book.cover` path it
would use is ready). First-photo covers for photo books are open.

## Resolution order (BookCover widget)
1. Real cover: EPUB cover image, Standard Ebooks/Gutenberg cover URL,
   first photo for photo books (cached to disk).
2. Generated cover: deterministic motif + palette from the brief.
3. Plain colour block with initials (only if 1 and 2 fail).

## Determinism
`motif = hash(book.id or title) % motifs.length`,
`palette = hash % palettes.length`. A book keeps its cover forever.
Optional `coverSeed`/`coverStyle` fields on Book (defaults derived from
id; backward compatible) allow Rename/Change-cover without breaking
`Book.fromJson` on old shelves.

## Title overlay
Titles are NEVER baked into art: Flutter draws them over the safe zone
(`x 40-360, y 360-540` bottom or `y 60-200` top), Fraunces with
Noto Sans Telugu fallback, auto-shrink (FittedBox, max 4 lines).
Left-edge spine hint: 2 dp darker strip, drawn in code.

## Recolour convention (when SVGs land)
File names `cover_<motif>_<variant>.svg`. Recolourables use only
`fill="#BG1"`, `"#BG2"`, `"#ACCENT1"`, `"#ACCENT2"`; the loader replaces
those strings with the palette hexes before rendering. Gradients may
reference the same four stops.

## Performance
Covers rasterise at display size and go through the image cache; the
shelf must scroll at 60 fps with 200 books. No SVG parsing per frame —
parse once per (motif, palette), cache the picture.
