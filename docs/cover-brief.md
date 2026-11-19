# Cover brief (for the artist / generator)

Deterministic generated covers for items with no cover art (web novels,
pasted links, photo books, PDFs, Telugu items). Full architecture is in
`assets/covers/README.md` — this file is what to draw.

## Canvas
- SVG, `viewBox="0 0 400 600"` (2:3). Under 15 KB each. Flat geometric /
  minimal, no text, no copyrighted characters.
- Only these SVG features (flutter_svg compatible): `path`, `rect`,
  `circle`, `ellipse`, `polygon`, `linearGradient`/`radialGradient`,
  `group` with `opacity`. No filters, no `foreignObject`, no external
  fonts, no blend modes.
- Safe text zone: Flutter draws the title over `x 40-360, y 360-540`
  (bottom variant) or `y 60-200` (top variant) — keep those areas calm.
  Two variants per motif where marked.

## The 12 motif families
1. **Moonlit peaks** (fantasy): moon over layered mountains.
2. **Starfield** (fantasy): crescent + scattered stars on deep gradient.
3. **Castle silhouette** (fantasy): distant battlements, mist band.
4. **Dragon-wing curves** (fantasy): two sweeping arcs, feather ticks.
5. **Ink-wash peaks** (cultivation): layered ridges + mist bands, misty.
6. **Lotus and rings** (cultivation): concentric rings, lotus arcs.
7. **Pagoda roofline** (cultivation): single roof silhouette, sun disc.
8. **Orbit rings** (sci-fi): planet + elliptical orbits, small moons.
9. **City grid** (sci-fi): skyline rectangles + window dots, horizon glow.
10. **Circuit constellation** (sci-fi): nodes + connecting lines, top zone.
11. **Sunset sail** (romance): gradient sea, tiny sailboat triangle.
12. **Cherry branch** (romance): diagonal branch, blossom circles.
13. **Rain and window** (mystery): vertical streaks, blurred pane light.
14. **Lighthouse** (mystery): beam triangles from a tower, dark sea.
15. **Forest trunks** (mystery): vertical trunks + fog bands.
16. **Keyhole** (mystery): centred keyhole glow on dark.
17. **Ornate frame** (classics): border frame, plain centre for text.
18. **Quill and book** (classics): open-book chevrons + quill curve.
19. **Laurel** (classics): two symmetric sprigs, centre empty.
20. **Ribbon grid** (non-fiction/PDF): geometric grid + bookmark ribbon.
21. **Bars and circles** (non-fiction): abstract bars + circle accents.
22. **Kolam lines** (Telugu): symmetric line pattern, respectful, abstract.
23. **Palm leaves** (Telugu): fan of long leaves from a corner.
24. **Gopuram steps** (Telugu): stepped pyramid silhouette, abstract only.
25. **Camera lens + page folds** (photos): lens circles + folded corners.
26. **Soft arcs fallback** (generic): concentric arcs on a gradient.

Aim for 24-36 SVGs: one variant each, two variants for the most-used
(moonlit peaks, orbit rings, ornate frame, kolam, arcs fallback).

## The 10 palettes
Each: background start/end + 2 accents + 1 ink (ink is 4.5:1+ on the
title zone).
1. Midnight violet `#1E1B4B>#6D28D9`, amber `#F5B84B`, ink `#F5F0E1`
2. Ember `#3B1D12>#C2410C`, cream `#FDEBD0`, ink `#FDEBD0`
3. Moss `#0F2A1F>#15803D`, mint `#BBF7D0`, ink `#EAF7EE`
4. Ocean `#0B1D33>#0369A1`, sand `#F5E6C8`, ink `#F5E6C8`
5. Rose dusk `#3B0F2E>#BE185D`, peach `#FFD9C7`, ink `#FFD9C7`
6. Ink and paper `#111827>#374151`, ivory `#F5F0E1`, ink `#F5F0E1`
7. Sunrise `#7C2D12>#F59E0B`, ivory `#FFF7E6`, ink `#FFF7E6`
8. Slate teal `#0F2D2D>#0F766E`, coral `#FF8A65`, ink `#F2EFE6`
9. Plum gold `#2A1038>#7E22CE`, gold `#E9C46A`, ink `#F6EFDD`
10. Dawn mist `#CBD5E1>#F1F5F9`, deep blue `#1E3A8A`, ink `#1E3A8A` (light)

## Recolourable variant
Ship key SVGs also with only 4 named fills so Flutter can recolour by
string replacement at load: `bg1`, `bg2`, `accent1`, `accent2`
(e.g. `fill="#BG1"`). Documented in `assets/covers/README.md`.

## Empty-state illustrations (same style, 240x180, 3 colours max)
Empty shelf, no search results, scanned PDF unsupported, offline, success.

## App icon
Adaptive, 108 dp: violet-to-amber moon-and-headphones mark; plus a
monochrome themed-icon variant for Android 13+.
