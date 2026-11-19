# Design rationale: Quiet Library at Night

## Personas
- **Night listener**: bed, screen mostly off, mid-range Android with an
  aggressive task killer. Needs: resume in 2 taps, screen-off playback that
  survives, giant readable controls, zero glare.
- **Collector**: web novels + EPUBs + PDFs + photographed Telugu pages.
  Needs: fast shelf triage (what's new, what's cached), honest status
  ("Fetching next chapter", "6 min buffered").
- **Telugu reader**: mixed-script books. Needs: no tofu boxes, taller line
  height, Telugu-first search — never a second-class path.

## Key journeys
1. **Resume tonight in bed**: open app → Continue card → big Resume →
   Reader opens instantly with "Preparing…" while audio is already queued.
   Screen off after 30 s; playback must not die.
2. **Add a web novel from Chrome**: Share → Audiobook → preview (title,
   method, word count, next-link found?) → Listen. Later chapters arrive
   as you listen; failures say what happened + Retry.
3. **Photograph a Telugu page**: Photos → Capture → ML Kit skipped for
   Telugu (says so) → Claude with live cost estimate → review → save to a
   photo book, possibly appended over several sittings.
4. **First run**: welcome line → pick a voice (size, honest speed note,
   download with pause/retry) → add first book. Skippable; empty shelf
   keeps the same tiles.
5. **Proofread a PDF by ear** (observed real use: agendas, drafts,
   statements of purpose): Import PDF → Book index → pick a section →
   listen at 1.25×, scrub by sentence to re-hear a paragraph. Documents
   get their own cover family and meta (pages, kind), never novel art.

## Navigation decision: bottom bar, not a drawer
Three top-level destinations only (Shelf · Find · Settings), so a bottom
NavigationBar wins: one-handed, always visible, zero learning curve. A
drawer is justified at 6+ destinations; we have 3, and a 13-item drawer
would bury the two things that matter (Resume, Find). Add stays an
extended FAB on the Shelf (contextual: you add *to the shelf*), collapsing
to icon-only on scroll. The Reader, Photos flow and browser hide the bar
— full-screen tasks get full screen.

## Defect map (screenshot review → fix)
| # | Defect | Fix |
|---|---|---|
| 1 | FAB covers content, no bottom padding | ShelfInsets bottom padding; FAB above mini-player; collapse to icon on scroll |
| 2 | Two now-playing surfaces | Mini-player when audio loaded; hero only when idle; 5-item carousel when several in progress |
| 3 | Mini-player identity ≠ shelf identity | Same BookCover everywhere (file art or generated; monogram only at small sizes) |
| 4 | "Chapter 2 · Chapter 1" collision | Never two "Chapter" labels; "Part n of N" or the real title; hide generic auto-titles |
| 5 | Hero play becomes waveform icon | True pause icon reflecting state, matching the mini-player |
| 6 | Text clipped hard under controls | 24 dp gradient fade into the sheet |
| 7 | Skip icons mean "seconds" | Chevrons ‹ › in tonal circles + first-run hint; skip-bars stay chapter-only |
| 8 | Red kind dot reads as error | KindMarker: neutral icon + text, no red anywhere except errors/destructive confirms |
| 9 | Cover monotony (same circles) | Kind-first families, document motifs, shelf-aware least-used assignment, persisted coverSeed |
| 10 | Title duplicated (cover + caption) | Cover text rule: title on art at large sizes, monogram at small sizes; captions carry progress + kebab only |
| 11 | Status band louder than the book | 2 dp progress line + one status line above the scrubber; details on tap |
| 12 | Inconsistent control row, stateless bookmark | Four identical tonal chips; bookmark filled state + "Bookmark saved" |
| 13 | Scrubber "12 / 21" unitless, no time | "Sentence 12 of 21 · ~3 min left", preview on drag |
| 14 | Muddy highlight + competing bar | 24% amber, full text colour, paragraph bar removed (muted 2 dp at most) |
| 15 | Ambiguous top bar | "Filter & sort" labelled button + status chips; Voice Lab moved to Settings (icon removed from shelf) |
| 16 | Low-contrast kebab, ambiguous progress | Kebab in caption strip (grid) / trailing row (list); one accent bar on neutral track |
| 17 | Three background families at once | One dark family everywhere; true black only as a reader theme |

## Information architecture
Shelf (Home) · Add (sheet, not a destination) · Settings. Everything else
(Reader, Book index, Find, Web link, Browser, Photos, Voices/Lab, Log) is
one tap from those three. Now Playing is the soul: persistent mini-player
everywhere else, full Reader on tap.

## Why this look
A reading nook, not a streaming clone: near-black violet surfaces, one
amber accent reserved for progress and the current sentence, teal for
"ready/offline". Content carries the colour (covers); chrome stays
neutral. Fraunces gives shelf character; Literata is built for long-form
reading; Inter keeps dense UI legible; Atkinson covers accessibility.
Nothing here needs an account, a server, or the cloud — the UI says so
where it matters (onboarding, AI features).
