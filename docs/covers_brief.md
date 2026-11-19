# Covers brief (standalone artist brief)

Deterministic generated covers for shelf items with no real cover art:
web novels, pasted links, PDFs, photo books, Telugu items, classics/EPUBs
without embedded art. This file is what to draw. The engineering side
(resolution order, determinism, overlay, performance) lives in
`assets/covers/README.md`.

Supersedes `docs/cover-brief.md`: the DOCUMENTS family is now the priority,
the palette set is the 20-palette table below, and assignment is
shelf-aware (least-used first), not pure hash-mod.

## 1. Canvas and hard constraints

- SVG only, `viewBox="0 0 400 600"` (2:3 portrait). Each file **under 15 KB**.
- Allowed SVG features only (flutter_svg compatible): `path`, `rect`,
  `circle`, `ellipse`, `polygon`, `polyline`, `line`, `linearGradient` /
  `radialGradient`, `group` with `opacity`.
- Forbidden: filters (`fe*`), `foreignObject`, external / embedded fonts,
  blend modes (`mix-blend-mode`, `opacity` tricks to fake blends are fine
  only via plain group opacity), scripts, animations, raster images,
  base64 blobs.
- Flat geometric / minimal style. No text, no letters, no numbers, no
  copyrighted characters, no stock-art tracing.
- Titles are NEVER baked into the art. Flutter draws the title over the
  safe zone (see section 2).

## 2. Safe text zones and variants

Flutter overlays the title in one of two zones:

- **Bottom variant:** `x 40-360, y 360-540`.
- **Top variant:** `x 40-360, y 60-200`.

Rules for every motif:

- Keep the active text zone calm: low-contrast background wash or soft
  gradient only. No hard edges, dots, or high-contrast shapes crossing it.
- Keep the detail / focal point in the opposite third of the canvas.
- Design every motif so it works in **both** variants (focal mass can sit
  top-third for bottom-text, bottom-third for top-text).
- To stay within the 24-36 file budget, ship **two variants** (top-safe and
  bottom-safe) only for the most-used motifs: folded page corner, ruled
  lines + margin rule, ribbon bookmark on grid, ornate border, moon over
  mountains, orbit rings, kolam lines, fallback arcs. All other motifs ship
  one (bottom-text) variant; the recolour system covers the rest of the
  variety.

## 3. Motif families (prompt-ready)

Aim for **24-36 SVGs total**. File names `cover_<motif>_<variant>.svg`,
variant is `top` or `bottom` (e.g. `cover_ruled_bottom.svg`).

### A. DOCUMENTS (priority — draw these first; never fantasy art here)

Office / paper / non-fiction visual language only. Muted Paper-group
palettes suit this family best.

1. **Folded page corner.** Off-white page rectangle centred on a deep
   desk-colour ground; one large dog-eared corner fold rendered as two
   triangles (page face + fold shadow). Faint horizontal ruled lines stop
   short of the fold. Calm bottom third.
2. **Ruled lines + margin rule.** Full-bleed lined-paper field: evenly
   spaced thin horizontal rules, one vertical margin rule at x~90 in
   accent. A single accent underline stroke marks the focal line outside
   the text zone. Nothing else.
3. **Stacked bars + line-chart.** Three ascending vertical bars (accent1,
   accent2, ink at low opacity) rising from the lower-middle; one thin
   polyline trend crossing above them with two dot nodes. Plenty of empty
   ground above/below for text.
4. **Ribbon bookmark on grid.** Subtle square grid (thin lines, low
   opacity) over a flat ground; one vertical bookmark ribbon descending
   from the top edge with a V notch, ending above the text zone. Small
   circle seal where ribbon meets grid.
5. **Clipboard.** Rounded-rect board centred in the top two-thirds, clipped
   by a small trapezoid clip at top centre; 3-4 short paragraph bars on
   the board. Board slightly darker than ground; clip in accent.
6. **Sticky-note pair.** Two overlapping rotated squares (accent1,
   accent2) in the top half, each with 2-3 short line bars suggesting
   writing; soft offset shadow rectangle beneath (flat path, no blur).
   Ground flat, text zone untouched.
7. **Abstract paragraph blocks.** Three staggered rounded text-block bars
   (varying widths, one accent, rest low-opacity ink) stacked in the top
   half like an article layout; a small accent square bullet. Strictly
   geometric, no letterforms.

### B. Classic / EPUB

Warm Bookbinder palettes. Centres stay plain for the title.

8. **Ornate border, plain centre.** Double-rule rectangular border with
   small corner flourishes (simple arcs/dots); centre completely empty.
   Border in accent1, inner rule thin accent2.
9. **Open book + quill.** Symmetric open-book chevrons (two mirrored
   quadrilateral pages) low-centre-top; one diagonal quill curve with
   three barb ticks arcing over them. No text on pages.
10. **Laurel.** Two symmetric curved sprigs of small ellipse leaves
    framing an empty centre; tied with a small arc bow at the bottom of
    the wreath, above the text zone.
11. **Art-deco fan.** Radiating thin arcs from a bottom-centre point
    (above text zone) with three concentric arc bands and dot terminals.
    Symmetric, gold-on-dark.

### C. Fantasy

12. **Moon over mountains.** Pale disc moon in upper third; three layered
    mountain polygons receding downward, lightest at back. Mist band
    (flat rect, low opacity) between layers.
13. **Crescent + starfield.** Dark gradient ground; one crescent (two
    overlapping circles, back one ground-coloured); 15-25 small dot/box
    stars scattered, denser away from text zone.
14. **Castle silhouette.** Distant battlement silhouette (rectangles +
    crenellation notches) on the horizon line; flat mist band over it;
    small moon dot. Foreground plain.
15. **Dragon-wing curves.** Two large sweeping arcs from opposite edges
    crossing mid-canvas, with short feather ticks along the upper arc.
    No creature depiction, curves only.

### D. Cultivation

Ink-wash feel via layered flat ridges + mist bands (no gradients tricks
beyond the standard bg gradient). Ink & Mist palettes.

16. **Ink-wash peaks + mist.** Four to five overlapping soft ridge
    polygons fading light-to-dark downward, separated by horizontal mist
    bands (white, low group opacity). One red seal-square accent dot.
17. **Lotus + rings.** Concentric thin circles centred upper-middle; lotus
    suggested by 5-7 symmetric petal arcs (paths only) at the ring
    centre. Text zone clear water-plain.
18. **Pagoda roofline.** Single elegant upturned-eave roof silhouette
    (one wide path) against a sun disc; stepped suggestion via two stacked
    eave lines. Lower two-thirds empty.
19. **Crane over moon.** Full moon disc; one minimalist crane in flight
    (three curved strokes: body arc + two wing arcs) crossing it. Nothing
    else.

### E. Sci-fi

Dusk palettes (orbit blue, teal circuit).

20. **Orbit rings + planet.** Solid planet circle off-centre with small
    shadow crescent; two thin elliptical orbit rings crossing it; two
    tiny moon dots on the rings.
21. **Skyline grid.** Low horizon glow band; skyline of flat rectangles
    of varying heights sitting on it; scattered window dots (small
    squares) on buildings only. Sky plain for text.
22. **Circuit constellation.** 6-9 node dots joined by thin straight
    traces with 45-degree elbows, clustered in the top half; two traces
    end in small ring pads. Bottom half plain.

### F. Romance

Soft Dusk palettes (peach dusk, sorbet).

23. **Sunset sailboat.** Horizontal sea gradient; low sun disc half-dipped
    at horizon; tiny sailboat (hull trapezoid + two triangle sails) small
    and centred away from text zone. Generous plain sky.
24. **Cherry branch.** One diagonal branch path from a corner with 5-8
    small blossom circles (accent + ink-dot centres); petals suggested by
    clustered dots only. Opposite zone empty.
25. **Rain window.** Vertical thin streaks (varying opacity) over a soft
    pane-light radial glow; one small blurred leaf/heart-negative-space
    Boy-meets-girl hint kept fully abstract — streaks and glow only, no
    figures.

### G. Mystery

Dark grounds, single light source.

26. **Lighthouse.** Simple tapered tower silhouette on rocks at the side;
    two long beam triangles (low-opacity accent) sweeping across the
    canvas above the text zone; dark flat sea below.
27. **Trunks + fog.** 4-6 vertical trunk rectangles receding in opacity;
    two horizontal fog bands crossing them. Foreground and text zone
    plain.
28. **Keyhole.** Near-black ground; centred keyhole shape (circle + tapered
    trapezoid) glowing accent with concentric glow rings (flat low-opacity
    circles). No other detail.

### H. Telugu (respectful abstract only)

Regional palettes (indigo & turmeric, kumkum & cream, palm green).
Geometric reverence, never deity figures or temple-interior detail.

29. **Kolam lines.** Symmetric white-line kolam-inspired geometric loop
    pattern (interlaced arcs around a dot grid) on a deep ground, kept to
    the top half. Abstract and respectful.
30. **Palm leaves.** Fan of 5-7 long tapered leaves radiating from one
    corner in two greens; centre rib line per leaf. Opposite corner plain.
31. **Gopuram silhouette.** Stepped-pyramid silhouette (stacked shrinking
    rectangles, abstract only, no sculpture detail) against a sun disc;
    flanking plain sky.

### I. Photos

32. **Lens + paper-corner folds.** Large concentric lens circles
    off-centre-top with a small viewfinder dot; two folded paper corners
    (small triangles) at opposite canvas corners suggesting prints.
    Lens teal-grey palette default.

### J. Generic fallback (use sparingly)

33. **Soft arcs.** Concentric arcs rising from the bottom corners over a
    plain gradient; no focal object. Used only when no family fits — shelf
    assignment should prefer a real family first.

Ship list guidance: all 33 motifs above at one variant each = 33 files
(inside budget); add second (top) variants for folded corner, ruled lines,
ribbon grid, ornate border, moon, orbit rings, kolam, arcs to reach ~36
only if artist capacity allows — otherwise hold at one variant each.

## 4. The 20 palettes (exact values — do not improvise hexes)

Columns: background gradient `bg1 -> bg2`, `Accent1`, `Accent2`, `Ink`
(ink is 4.5:1+ on the title zone). Recolourable SVGs use these as
`BG1 / BG2 / ACCENT1 / ACCENT2` placeholders (see section 6).

### Bookbinder (classic / EPUB default)

| Name | bg1 -> bg2 | Accent1 | Accent2 | Ink | Use for |
|---|---|---|---|---|---|
| Oxblood | #3A1218 -> #5E1F2B | #C8A15A | #E8D8B0 | #F6EBD4 | Classics, drama |
| Bottle green | #10281F -> #1F4A38 | #C9B27C | #8FB59B | #F1EAD6 | Classics, essays |
| Navy cloth | #101D33 -> #1E3A5F | #D4B483 | #7FA3C7 | #F3EEE2 | Classics, history |
| Tobacco | #3B2514 -> #6B4423 | #E3C48E | #B9855A | #FAF0DC | Memoir, vintage non-fiction |

### Ink & Mist (cultivation default)

| Name | bg1 -> bg2 | Accent1 | Accent2 | Ink | Use for |
|---|---|---|---|---|---|
| Celadon mist | #1C2B2A -> #3C5A56 | #BFD8CF | #8FB5A9 | #EEF5F1 | Cultivation, calm fantasy |
| Cinnabar & ink | #1A1A1F -> #2E2E36 | #C8472F | #E9E2D0 | #F4EFE3 | Wuxia, action cultivation |
| Pale jade | #E6EEE5 -> #C9DAC8 | #2F5D4E | #6B9A86 | #1C3A31 | Light-ground cultivation, daytime |
| Storm slate | #1F2933 -> #3E4C59 | #9FB3C8 | #D9E2EC | #F0F4F8 | Mystery, bleak cultivation |

### Dusk (fantasy / sci-fi / romance default)

| Name | bg1 -> bg2 | Accent1 | Accent2 | Ink | Use for |
|---|---|---|---|---|---|
| Peach dusk | #3D1F2E -> #A24A4A | #F7B58C | #FBE3C9 | #FFF4E8 | Romance lead |
| Teal circuit | #07242B -> #0E5A66 | #6FE3D1 | #FF8F73 | #E8FBF7 | Sci-fi lead |
| Orbit blue | #0B1530 -> #1B2F6B | #8FB8FF | #F4F1DE | #F4F1DE | Space fantasy, sci-fi alt |
| Sorbet | #FBE5D6 -> #F6C6B4 | #D9574A | #3B6E8F | #3A1F1A | Light-ground romance, daytime |

### Paper (DOCUMENTS / PDF default)

| Name | bg1 -> bg2 | Accent1 | Accent2 | Ink | Use for |
|---|---|---|---|---|---|
| Manila folder | #E9DDBF -> #D8C79B | #8A5A2B | #3F5F7A | #2B2112 | PDFs, non-fiction lead |
| Blueprint | #14304F -> #1E4A78 | #BFD9F2 | #F2F7FB | #F2F7FB | Technical docs, sci non-fiction |
| Graphite | #202124 -> #3A3D42 | #B7BDC6 | #E8EAED | #F5F6F7 | Essays, neutral docs |
| Typewriter cream | #F2EEE4 -> #E3DCCB | #2F3B4A | #A0553A | #232B36 | Light-ground docs, letters |

### Lens (photos default)

| Name | bg1 -> bg2 | Accent1 | Accent2 | Ink | Use for |
|---|---|---|---|---|---|
| Lens teal-grey | #1D2A33 -> #44606F | #E7C8A0 | #9ECAD6 | #F3F7F8 | Photo books |

### Regional (Telugu default; respectful abstract only)

| Name | bg1 -> bg2 | Accent1 | Accent2 | Ink | Use for |
|---|---|---|---|---|---|
| Indigo & turmeric | #16204A -> #2B3A7A | #E0A82E | #F6E3B0 | #FBF3DC | Telugu lead |
| Kumkum & cream | #5A1620 -> #8E2A35 | #F3DFB8 | #E8A15A | #FFF3DF | Telugu festive |
| Palm green | #14301F -> #2C5F3B | #D8E6A8 | #F0E4B8 | #F7F3DC | Telugu pastoral |

## 5. Assignment rules (for the implementer; artist context)

- **Kind picks family first:** PDF / non-fiction / web-doc → DOCUMENTS or
  Paper palettes (never fantasy art); EPUB classic → Classic + Bookbinder;
  fantasy → Fantasy + Dusk; cultivation → Cultivation + Ink & Mist; sci-fi
  → Sci-fi + Dusk; romance → Romance + Dusk; mystery → Mystery (+ Storm
  slate allowed); Telugu → Telugu motifs + Regional palettes; photo book
  without photos → Photos + Lens; anything else → fallback arcs (sparing).
- **Shelf-aware least-used:** within the chosen family, assign the
  least-used motif + palette combination currently on the shelf; break
  ties with `hash(book.id)`. This keeps neighbours visually distinct.
- **Persist:** store the result in `coverSeed` / `coverFamily` on the Book
  so a book keeps its cover forever (rename / reimport must not reshuffle).
- **Never bake titles;** Flutter overlays them (see README). Spine strip
  (2 dp darker edge) is drawn in code, not in the SVG.

## 6. Recolour convention

- Ship key SVGs also as recolourable templates: the only four fills used
  are the literal placeholders `fill="#BG1"`, `fill="#BG2"`,
  `fill="#ACCENT1"`, `fill="#ACCENT2"` (gradient stops may reference the
  same four). No other hex literals in a recolourable file.
- The Flutter loader string-replaces those four tokens with the assigned
  palette hexes before rendering. Keep the tokens uppercase exactly as
  shown; keep a non-recolour (fixed-hex) copy only where the design
  depends on exact contrast (e.g. light-ground variants).

## 7. Empty-state illustrations (same style, 240x180, max 3 colours each)

Small flat companions, same geometric language, no text:

1. **Empty shelf:** bare shelf plank (horizontal bar) with three book
   gaps — two upright rects and one leaning rect — generous whitespace.
2. **No results:** magnifier (ring + handle) over three short result bars,
   the third bar broken / offset.
3. **Scanned PDF unsupported:** document rect with folded corner crossed by
   a diagonal bar; small scan-line ticks down one side.
4. **Offline:** cloud outline (three arcs) with a diagonal slash and two
   small disconnected dots below.
5. **Success:** open-book chevrons with a checkmark arc above; two small
   confetti dots.

## 8. App icon

- **Adaptive, 108 dp:** moon-and-headphones mark — crescent moon cradled
  by symmetric headphone arcs with two ear-cup rects; violet-to-amber
  ground (forward-compatible with the Oxblood / Orbit blue range).
  Foreground must survive circular / squircle masks: keep all detail
  inside the central 72 dp circle.
- **Monochrome themed variant (Android 13+):** single-colour (black)
  version of the same mark on transparent, no gradients — one path group
  for the moon, one for the headphones.
