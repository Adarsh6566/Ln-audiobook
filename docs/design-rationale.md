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
