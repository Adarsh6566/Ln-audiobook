# Redesign test checklist (TEMP — delete after the test pass)

Milestone rule: no `r`/`R` until a batch is announced complete.
Full restart (R) after every batch. Test on the mid-range Android phone;
spot-check Windows desktop where noted.

## Batch 0 — already landed (retest in full pass)
- [ ] Theme: Midnight Ink default; Paper / AMOLED / System all render;
      Ember + Moss accents; Material You toggle (Android 12+)
- [ ] Fonts: Fraunces titles, Inter UI, Literata reading, Telugu
      fallback everywhere (no tofu in mixed text), JetBrains Mono log
- [ ] Reader: sentence highlight + 3dp bar; read-dim; status strip
      states (ready/buffered, preparing, fetching, offline, error +
      detail sheet Retry + log link); tap-jump + toast; Back-to-current
      pill; 72dp play; haptics; overflow menu (text/voice/continuous/
      sleep-coming-soon/keys/report); keyboard shortcuts; text settings
      sheet (face/size+live EN+TE preview/backgrounds); reader
      backgrounds Night/Paper/Sepia/Sage/Black; Telugu line height
- [ ] Shelf: pinned bar, filter button + sheet, grid/list toggle fixed
      under header, square→paperback tiles, overlay bar + kind icon +
      dark-blue progress, per-tile ⋯ menu, generated + EPUB covers
- [ ] Voice Lab: voices/threads/benchmark/audio-files + confirm dialog
- [ ] Covers: generated deterministic per book; EPUB art imported;
      "Use generated cover" revert; 16 palettes
- [ ] Settings: Look & feel dropdown + accent + dynamic + titles
      switch; Reading face/background; AI key; Storage patterns

## Batch 1 — streams landing (analyze-verified each)
- [x] A: Add sheet LANDED + WIRED (FAB opens it; old menu deleted)
- [x] B: Book index LANDED (header/Resume/statuses/search/>8/
      jump-to-current/scrollbar/empty state)
- [x] C: Find a book LANDED (autofocus+clear+Search btn, recents,
      All/EN/TE toggle default All, grouped results, progress,
      covers, Read/Download, empty state, key-gated AI card,
      licensing sheet, error+Retry)
- [x] D: Add web link LANDED (paste+clear, Chrome banner, method
      chips, word count, next-link row, 300-char quote, Listen/Try
      another/Open-in-browser, bot banner, multi-chapter notice) +
      browser LANDED (URL pill, Use-this-page, hint, error+Retry)
- [x] E: Photos flow LANDED (stepper, capture counter, reorder
      list, engine cards + live estimate + no-key state, per-page
      chips + cancel, review/save untouched; confidence tint +
      rotate honestly skipped — need model/package changes)
- [x] F: Settings regroup LANDED (Playback incl. speed default +
      Voice Lab entry, Reading, Look&feel, AI chip, Storage note,
      Help/About) + log LANDED (mono, newest-first, filters, Copy)
- [x] G: Onboarding LANDED (3 steps, skip, shows once, empty shelf
      kept for afterwards)

## Batch 2 — N + T + L banked, P/Q to go
- [x] N: Bottom NavigationBar (Shelf/Add/Settings) + mini-player
      docking + shelf Telugu chip LANDED (dynamic cast replaced
      with real `b.telugu` now that T is in)
- [x] T: Telugu Book flag LANDED (detection at import for
      epub/pdf/photos, threshold 0.05, compat tests)
- [x] O: Book index overflow menu LANDED (Rename / generated /
      Remove via shared helpers; pops to shelf on Remove)
- [x] L: Lock-screen art LANDED (artUri from saved covers, 10s
      rewind pinned; device check by owner)
- [x] W: Windows two-pane Reader LANDED (>=840dp chapter pane;
      phone layout untouched; Chapters button hidden on wide)
- [x] P: PDF first-page cover via pdfrx LANDED (2.13.1 resolved,
      render-at-import with full fallback; owner must confirm
      Windows Dev Mode + Android/Windows builds)
- [x] Q: Widget + golden tests LANDED (cover determinism/initials/
      kindColor, reader-text unit tests incl. #4 empty-chapter,
      golden shells awaiting masters) + smoke finders FIXED (add
      sheet labels, Voice Lab entry, Telugu check moved to lab,
      YOUR LIBRARY count)

## Redesign round 2 (v2 brief) — COMPLETE, ready for test pass
- [x] P7: covers_brief.md + README (assignment, recolour, perf;
      old cover-brief.md removed)
- [x] Rationale: nav decision + proofreading journey + 17-defect map
- [x] P2: theme tokens aligned (light primaries/secondary/tertiary,
      headline 26, label spacing, chips 8dp, ShelfInsets);
      flutter_svg BLOCKED (needs xml<=7.0.1; EPUB dep untouched —
      owner call: downgrade xml or drop SVG icons)
- [x] P1: Book model LANDED (favourite, deletedAt/trash + purge,
      coverSeed/Family kind-first; compat tests)
- [x] P3: Covers rework LANDED (20 palettes/6 families, doc motifs,
      monogram path, contrast test min 5.36)
- [x] P4: Shelf rework LANDED (status chips, Filter&sort sheet,
      search, 96dp rows + monograms, hero/carousel, FAB collapse +
      padding, trash + undo, select mode)
- [x] P5: Reader fixes LANDED (status line + hairline, 24dp fade,
      collapsible sheet, chevrons + hint, scrubber units + ETA,
      tonal chips, bookmark state, 0.24x highlight, line
      spacing/margins/intensity, reduce-motion)
- [x] P6: Settings regroup (8 groups, Voices + Trash screens) LANDED
      (Trash list wires up now that P1 model landed — P6 TODO done
      by owner test, or follow-up to bind trashed/restore/purge)
