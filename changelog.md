# Changelog

Summarised record of changes made in this repo. Newest first.
Per-entry detail lives in the commit messages and linked GitHub issues.

## 0.8.0+19 — 2026-12-15

### Added: AI Providers (Claude, OpenAI, Gemini, DeepSeek, OpenRouter, Groq, Mistral)
- Settings → **AI Providers**: one key per provider (masked after saving, show/hide while typing, replace, remove, **Test connection**, **Delete all keys**), a chosen model per provider (live model list with context sizes and capabilities, built-in list as a fallback, any model ID can be typed), an active provider, and an optional override per feature (chapter finding, photo page reading, web search). A model that lacks what a feature needs (for example images for photo reading) cannot be chosen for it.
- The three AI features (chapter finding, photo OCR, web search) now go through one provider-independent `AiService`; each provider has its own adapter (auth, token-limit parameter, JSON/schema support, vision limits, web-search mechanism, error codes), with typed, readable errors for a rejected key, no credits, rate limit, unavailable model, network failure and malformed reply. Streaming is implemented for Claude, OpenAI-style providers and Gemini (no feature uses it yet).
- Existing Claude users: the saved key stays where it was and Claude stays active with the same models as before (Haiku 4.5 for chapter finding, Opus 5.5 for photo reading and search). Nothing to re-enter; old `settings.json` files load unchanged.
- Keys are scrubbed from error text; the AI screen says plainly that using a provider sends the relevant content to it.
- Photo import: the AI option now shows the chosen provider and why it is unavailable (no key, or the model cannot read images); the per-page cost estimate is shown only for Claude.
- Not changed: `Library.audioFormat`, Book JSON, pinned dependencies, the offline fallbacks (basic detection, ML Kit), rule 6 (chapter finding returns block numbers and links only).
- Not verified: real calls to any provider (needs real keys; tests use a fake HTTP client against each provider's documented API shape), Android/phone behaviour.

## 0.7.2+18 — 2026-12-15

### Fixed: cloned voices
- Very short lines (like "No.") occasionally made Pocket run away to ~38 s; clones now cap generation and retry, and a bad cut is no longer cached forever.
- The loudness limiter distorted clones (it was clipping 11-21% of samples). Clones now fit their peaks; preset voices keep their exact level.
- A stereo recording with out-of-phase channels was averaged to silence; it now uses the louder channel.
- Truncated or wrong-rate cached WAVs are now regenerated instead of reused. Cloned-voice audio is regenerated once after updating.
- New imports get noise reduction (cuts copied background hiss; word error did not measurably improve).
- Chapter index: "Go to…" and "Current" always sit side by side.

### Not fixed / not verified
- The garbling you heard on the phone was NOT reproduced on Windows, so its cause is unidentified. These are the defects that could be measured; they may or may not be what you heard. Listening script: last section of `docs/voice-cloning.md`.
- Reverberant reference recordings still clone poorly (no reliable detector). MP3-vs-WAV clone comparison was not run (no encoder here).
- Awaiting device verification: all cloned-voice playback on Android.

## 0.7.1+17 — 2026-12-15

### Changed: every book opens on its chapter index and nothing plays by itself
- Online novels, EPUBs and PDFs all open on the same chapter index (shelf tap, Find a book, Add link, new import). Before, a web novel went straight into the reader and started speaking, as did Find a book, Add link and the shelf's Resume button.
- Opening a chapter or tapping **Resume reading** shows the reader at your saved place, paused; narration starts only when you press play. The chapter that is already playing is left playing, the mini player is unchanged, and picking a chapter in the reader's own list keeps playing if it was playing.
- Online novels: the index screen reads the full chapter list with a loading state, an error with Retry and a plain "no chapter list was found" note (with "Open the chapter directly", which keeps the old next-link behaviour). Find a book no longer downloads chapter text up front; text is fetched when you open a chapter. The list is cached on the book; the refresh button re-reads it.
- PDF chapters now show the page they start on ("p. 12"); EPUB contents entries that repeat a target are dropped even when not next to each other. Read chapters are ticked for every kind of book, in the index and in the reader's list.
- Not changed: `Library.audioFormat`, text extraction, chapter titles (PDF fallback stays "Pages 1–10"), progress, bookmarks and cached audio. `Book` JSON gains an optional per-chapter `page`; old shelves load unchanged.
- Added `Library.addWebBook`, optional `autoplay` on `ReaderController.listenTo`/`jumpTo`, test seams on `BookIndexScreen`. Audit and decisions: `docs/index-first-audit.md`. Tests: `index_first_test.dart` plus additions to the EPUB, PDF and library compatibility tests.
- Awaiting device verification: the flow on an Android phone (share from Chrome into Add link, live novel sites, background playback after pressing play) and the Windows smoke tests (`integration_test/`) were not run in this pass. `flutter test` has 10 failures, all in `golden_test.dart` (pixel mismatches that also occur on the untouched 0.7.0+16 checkout).
### Added: MP3 voice samples for voice cloning
- Voice cloning now accepts MP3 as well as WAV. Cause of the old rejection: the app only had a WAV decoder. MP3 is decoded on the device with a pure-Dart decoder (`glint_audio_pure` 0.7.0, MIT); nothing is uploaded. The decoded audio goes through the same mono / 24 kHz / trim / normalise preparation, and your file is left untouched.
- MP3s at 32, 44.1 and 48 kHz work (almost all recorders and phones). Low-rate MP3s (24, 22.05, 16 kHz...) and M4A/AAC, FLAC, Ogg, WMA are refused with advice to export as WAV or a 44.1 kHz MP3; copy-protected files, damaged, empty, too-short and over-5-minute files get their own messages. Only the first 60 s of an MP3 is read.
- Tests: MP3 fixtures (LAME, several rates and bitrates, mono and stereo, truncated, corrupt), an MP3 import widget test, and a gated end-to-end Pocket synthesis from an MP3 (passed on Windows). Awaiting device verification on Android.

## 0.7.0+16 — 2026-12-15

### Changed: reading screen
- Quieter, flatter look: no gradient fade over the text, no shadow on the transport sheet, a hairline edge instead; a quick fade between chapters (none with reduced motion).
- Top bar is now close, title (book and chapter), Chapters, Text settings and a menu. "Aa" moved from the transport chips to the top bar.
- Distraction-free mode (menu, "Focus" chip, or the F key; Esc leaves): hides the bars and transport, leaving a small play and exit pill. On Android it also hides the system bars.
- Chapter list in the reader is the lazy, searchable list from the book screen (search, Go to…, Current, previous/next), opens scrolled to the current chapter, and sits over the reader so nothing changes until another chapter is picked. Previous/next chapter buttons also sit at the end of the chapter text.
- Auto-scroll only moves the page when the spoken paragraph nears an edge (it used to re-centre on every paragraph), never while you are scrolling, and shows "Back to current" once you have scrolled away from the spoken text. Transport keeps a phone-like width on wide windows.
- Unchanged: highlight, tap-to-jump, scrubber, speed, sleep timer, keyboard shortcuts, lock-screen and background playback, single audio player.
- Awaiting device verification: distraction-free system bars, touch scrolling feel and the new top bar on an Android phone. The top bar, transport and focus pill are not covered by widget tests because they read the app-wide services singleton; the chapter text, follow and pill logic are (`chapter_view_test.dart`).

### Added: reader fonts and typography
- Import your own .ttf or .otf for the reading screen (Aa panel, or Settings → Reading → Imported fonts). The file is checked (header, table directory, required tables, 16 MB cap) before it is copied into the app's private folder; corrupt, truncated, .woff and .ttc files are refused with a plain message. Imported fonts show a preview, and can be selected, renamed or deleted; "Default" returns to the built-in face. Survives restarts. The font is used for chapter text and headings only; Telugu and symbols fall back to the bundled fonts, so they never show as boxes.
- Text panel regrouped (Font, Size and spacing, Layout, Theme, Highlight): new paragraph spacing, four margin/reading-width levels, left or justified text, "Reset to defaults". Themes reuse the existing reader backgrounds (Paper, Night, Sepia, Sage, True Black).
- New optional settings keys: `readerMargin`, `paragraphSpacing`, `textAlign`. Older `settings.json` files load unchanged (`wideMargins` maps onto the margin level). Imported fonts live in `fonts/` with their own `index.json`.
- Display-only: sentence splitting, highlight positions and cached audio are untouched, so `Library.audioFormat` is not bumped.
- Awaiting device verification: file picker and font rendering on an Android phone (unit and widget tests only).
### Added
- Voice cloning (Settings → Voice management → Voice cloning). Import a WAV of your own voice (or one you have permission to use), name it, and it becomes a narrator in the voice list under "Pocket". Everything happens on the device; the recording never leaves it. A plain-language explainer and consent step come first, the recording is checked (silence, length, clipping, noise, format) and cleaned up (mono, 24 kHz, trimmed, levelled), and profiles can be tried, used, renamed and deleted. Needs a one-time 198 MB download of the Pocket TTS model (`csukuangfj2/sherpa-onnx-pocket-tts-int8-2026-01-26`, CC BY 4.0).
- Limits shown in the app: English only; an imitation; about 300 MB more memory while speaking; slower than the preset voices.
- Closing punctuation is added to text sent to cloned voices and over-long output is cut: on Windows, unpunctuated lines such as "Hello world" sometimes ran on for 38 seconds. Preset voices are untouched; no cache version change.
- WAV only for now (MP3/M4A/FLAC are recognised and refused with advice); no in-app recording.
- Details, measurements and open items: docs/voice-cloning.md.

### Not device-tested
- Everything about cloning on an Android phone (download, speed, memory, file picking, preview, background playback). Verified on Windows by unit, widget and a gated real-synthesis test; nobody has listened to how closely a clone resembles its speaker.

## 0.6.0+15 — 2026-12-14

### Also in this release
- Screen-off playback: the shelf prompt can be dismissed (it stays dismissed), explains why it asks, and Settings has a "Keep playing with the screen off" switch (on by default; off pauses when the app leaves the screen).

### Added
- Web novels now get a full chapter index. The app reads the novel's table of contents (link lists on the index page, JSON-LD, paginated indexes, a browser fallback for script-built pages), stores it on the book, and the book's chapter list shows every chapter up front. Chapter text is still downloaded only when a chapter is opened or queued. Books with no findable index keep following "next" links as before; old shelves open unchanged.
- Chapter list: lazy for 1000+ chapters, search by title or number, "Go to…" a chapter number, "Current", previous/next, and a "Read" tick on earlier chapters of web novels.
- Refresh button (web books) re-reads the index and appends new chapters without touching your place or bookmarks.
- Awaiting device verification: all of the above on a phone (verified here only by unit and widget tests with HTML fixtures, no live sites).
- Voices are grouped by engine (Piper, Kitten, Kokoro, Supertonic). The voice
  list shows each voice's language, download size, installed state, real size
  on disk, live download percentage, Retry after a failed download, and Delete,
  with an "Active voice / engine" banner on top.
- Four Kitten voices (Kitten Nano: Finn, Jude, Wren; Kitten Mini: Finn (Mini)),
  from `csukuangfj2/kitten-nano-en-v0_8-int8` and `kitten-mini-en-v0_8`. Each
  ran a real synthesis on Windows; they are marked "not yet checked on phones".
- Settings regrouped: TTS engine, Playback, Reading, Appearance, Background
  playback, Smart features, Storage and downloads (voice and generated-audio
  sizes, with a Clear button), Voice management (Voices, Voice Lab). No setting
  was added or renamed in the saved file.
- A downloaded model that is really a web page or text is now rejected and
  deleted instead of failing later at load.
- Engine plumbing for Pocket TTS (model type, files, reference clip). It is
  **not offered**: see docs/tts-engines.md.

### Not device-tested
- Kitten voices and the new voice list/Settings on an Android phone.
- The Windows UI smoke test could not build here (NuGet missing for the
  webview plugin); unit and widget tests pass.

## 0.5.2+14 — 2026-12-14

### Changed
- New app icon (blue headphones with an orange LN waveform) on Android and Windows.
- Dependencies upgraded within their constraints; `pdfrx` moved to 3.0.
  Held back on purpose: `sherpa_onnx`, `just_audio*`, `flutter_inappwebview`
  (need device retests), `dynamic_color` (2.x conflicts with this Flutter), `xml`.

### Not device-tested
- PDF import on `pdfrx` 3.0 was only covered by unit tests, not a real PDF in the app.
- The new icon has not been seen on a phone launcher.

## 0.5.1+13 — 2026-12-14

### Added
- Sleep timer in the reader menu: 15, 30, 45 or 60 minutes, a custom length,
  or "After this chapter". A countdown chip shows in the reader. If the phone
  delays the timer, the next sentence still stops playback.
- Speed and voice are remembered per book. Changing speed in the reader saves
  it for that book only; the default in Settings is untouched, and books with
  no saved choice use it. "Voice" in the reader menu picks a voice for the
  open book; cached audio is kept (no regeneration).
- Listening statistics (Settings): time actually listened, chapters and books
  finished, last 7 days. Stored on the device only.
- Library sort by "Date added".

### Changed
- UI redesign: new theme, navigation, library screen and mini player.
- Settings shows the correct version (it was hard-coded to 0.5.0+12).

### Known / not yet device-tested
- Sleep timer behaviour with the screen off under battery optimisation.
- Per-book voice switch and the countdown chip on a real phone.

### Earlier, shipped in this release

### 2026-11-20 — Fix #12: photo/EPUB/PDF import hardening (user to verify on device)
- Photo reorder verified against the Flutter 3.50 SDK: `onReorderItem`
  already adjusts for the removed item, so the plain
  removeAt/insert helper is correct — locked in with 5 unit tests
  (a stale `- 1` from the old API would silently corrupt page order).
- EPUB: malformed `container.xml`/package files now raise a clear
  `EpubFormatError` instead of an XML crash; encrypted (DRM) books are
  detected via `META-INF/encryption.xml` and refused in plain language.
- PDF two-column: the text library merges same-row fragments across the
  whole page, so lines are now re-split at gutter-wide word gaps
  (via `wordCollection` bounds) and ordered down one column before the
  other; single-column pages pass through untouched, and a false cut is
  harmless (same-row fragments rejoin). Test builds a two-column PDF
  and asserts left-before-right order.
- Half-scanned PDFs (≥3 and ≥10% pages with no text layer) are refused
  with the exact page numbers plus a pointer to Photos import, instead
  of shelving a mostly-missing book; a couple of blank pages stay fine.
- Verified: `dart analyze` clean (only pre-existing warnings);
  `pdf` + `photo_order` + `epub` suites pass (21 passed, 4 fixture skips).

### 2026-11-20 — Fix #11: custom HF voices round-trip + detection (user to verify on device)
- `voiceToJson`/`voiceFromJson` now persist everything (tuning,
  lang, all `VoicePack` fields incl. `hfPath`, raw-Piper flags,
  espeak data) with a `v: 1` marker; old saves load with the
  previous defaults; unknown model names fall back instead of
  throwing.
- Detection: searches subfolders (shallowest first) and records
  `hfPath`; raw Piper repos (`.onnx` + `.onnx.json`, no tokens)
  are accepted and converted; Telugu `te_*` raw-Piper repos get
  the Telugu voice + pronunciation dict automatically.
- Repo listing tries `main` then `master`, has a 30 s timeout, and
  reports gated repos / outages in plain language.
- UI: trust + licence note in the add dialog, >300 MB size
  confirm, per-voice `lang` (Telugu customs actually speak Telugu
  now), shared-pack delete warns which voices share it.
- New tests: full round-trip, legacy-defaults load, subfolder +
  raw-Piper (+Telugu) detection, branch fallback, gated-repo
  message, espeak validation, cancel + remove-during-install.
- Deliberately not done: `speakerId` range validation (needs model
  metadata), hard download-size caps beyond the confirm dialog.
- Verified: `dart analyze` clean; full suite 206 passed, 0
  regressions (only the 10 pre-existing golden tests awaiting
  owner masters).

### 2026-11-20 — Fix #10: verifying voice installer (user to verify on device)
- JSON install manifest with per-file sizes; `verify()` adopts
  legacy markers (or drops broken ones); corrupted/missing files
  refetch instead of being trusted; archives validated via
  `locate()`.
- Truncated downloads are rejected loudly and resume on retry
  (connect + stall timeouts; declared-vs-received length check;
  `Range` resume preserved); cancelled installs stay silent and
  keep the `.part` file; a dedicated cancel button sits next to
  the progress spinner.
- Removing a voice mid-install no longer resurrects it as
  "installed": the in-flight install is cancelled, its completion
  awaited (Windows file-lock safe), then the directory is deleted.
- Empty pronunciation dicts fail loudly instead of breaking all
  Telugu voices; shared espeak data is pruned when the last voice
  needing it is gone; early `No pronunciation data` check happens
  before downloading (archive packs keep the late check since they
  may bundle their own).
- Voice Lab no longer leaks per-sentence temp WAVs.
- 9 new tests (fake-server truncation/cancel/resume/adopt/drop,
  service-level cancel + remove-during-install, espeak validation).
- Deliberately left: per-file expected sizes come from the last
  successful install (no checksums — CDN would need a manifest
  format that does not exist); no free-space precheck (no portable
  API); progress denominator stays an estimate.
- Verified: `dart analyze` clean; full suite 200 passed, 0
  regressions (only the 10 pre-existing golden tests awaiting
  owner masters).

### 2026-11-20 — Fix #9: TTS engine supervisor (user to verify on device)
- Start timeout (60 s, typed `VoiceLoadError`): a dead/hung worker
  can no longer hang "Loading voice…" forever; corrupt models get a
  delete-and-redownload message. Missing-file and native-load errors
  keep their distinct messages.
- Exit watchdog: a mid-life isolate crash fails all waiting
  syntheses with `TtsCrashedError` instead of stalling the producer
  silently; the reader surfaces it and can start a fresh engine.
- Generational starts: a select/remove/threads change mid-load
  disposes the stale engine instead of installing the wrong voice;
  removed voices can no longer be resurrected by prewarm.
- Idempotent `dispose()` + synthesize-after-dispose fails fast
  instead of hanging.
- Deliberately untested by new unit tests: the supervisor needs
  real isolates + native models (no fake can exercise it). The
  existing real-voice `tts_engine_test` passes with these changes
  (Michael load+synthesize green on this machine), covering
  start/handshake/synth/dispose. Owner check: rapid voice
  switching in the picker, remove-while-loading, long sessions.
- `dart analyze` clean; full suite 191 passed, 0 regressions
  (only the 10 pre-existing golden tests awaiting owner masters).

### 2026-11-20 — Fix #8: next-link safety (user to verify on device)
- Loops and self-links stop instead of growing the shelf: a "next"
  URL already on the book ends the book (no visited-set model change
  needed — the chapter list IS the visited set).
- Downloaded chapters are gated: <30 words or paywall/login markers
  throw a user-readable error instead of being narrated. Imported
  books are never gated.
- Out-of-range `#part-N` throws instead of reading the wrong chapter
  under the right title.
- Backoff reverted after testing proved it fought the intended
  re-check-for-new-chapters feature (one download per open IS the
  discovery mechanism, not a poll loop).
- New `test/chapter_source_test.dart` (6 tests: loop, self-link,
  short page, paywall, re-check, bad part).
- Verified: `dart analyze` clean; reader + chapter-source suites
  green; full suite 191 passed, 0 regressions (only the 10
  pre-existing golden tests awaiting owner masters).

### 2026-11-20 — Fix #7: wider retries, stall re-check, awaited play, stale-index fallback (user to verify on device)
- Retryable failures widened: `http.ClientException`, `TlsException`,
  `CertificateException`, `OSError` join the retry set (dropped
  connections and TLS hiccups no longer fail immediately). Delays were
  already generation-checked; verified the fetch layer already has
  30 s send / 60 s body / 40 s browser timeouts, so no new timeout
  was needed (audit claim did not hold on re-read).
- Stall race fixed: completed-state re-checked after append, so a
  completion firing mid-append can't strand the player.
- `AudioOut.start` now awaits `play()` (missing/locked files surface
  instead of a silent "reading" with no sound).
- `jumpTo` falls back to `_restart` when the playlist was rebuilt
  under it instead of throwing on a stale index.
- Marks: unknown-length (`total: 0`) bookmarks are dropped, not
  stored — no more sticky bogus positions.
- New tests: dropped-connection retry, stale-index fallback.
- Verified: `dart analyze` clean; reader suite 31/31; full suite
  185 passed, 0 regressions (only the 10 pre-existing golden
  tests awaiting owner masters).

### 2026-11-20 — Fix #6: atomic writes + corrupt-file hardening (user to verify on device)
- `saveChapter`, `saveCoverBytes`, settings `_save`, recipes `_write`:
  all go through `.tmp` + rename now. A kill mid-write leaves the
  previous good file, never a half-written one.
- Startup can no longer die on corrupt types: `Library.open`,
  `loadChapter`, `RecipeStore.open`, `Settings.load` all treat
  TypeError like FormatException (quarantine shelf to `.broken`,
  chapter reads as missing, recipes/settings fall back to
  defaults/empty).
- Thread counts clamped to 1..16 on load and on update.
- Deliberately unchanged: format-marker + WAV + voice-install
  markers + log appends (safe by design or owned by #10).
- New `test/atomic_write_test.dart` (5 tests). Verified:
  `dart analyze` clean; reader suite 29/29; full suite 183 passed,
  0 regressions (only the 10 golden tests awaiting owner masters).

### 2026-11-20 — Fix #5, scoped to where it bites (user to verify on device)
- Finding: the feared book-advancement bug does NOT manifest — the
  only `PlayerControls` instance drives Voice Lab benchmark audio,
  while book UIs (`_Controls`, mini-player) already go through
  `ReaderController`. No controller wiring was changed.
- Real fix in scope: replay-after-finished restarts the whole lab
  sample from sentence 0 (`seek(0, index: 0)`); before it resumed the
  last sentence. Plus a guard comment so nobody reuses this widget
  for book playback later.
- No automated test (needs platform channels; no player fake in
  repo): verify in Voice Lab — play a sample to the end, press play,
  it restarts from the beginning.
- `dart analyze`: clean.

### 2026-11-20 — Fix #3: voice-keyed audio cache (user to verify on device)
- Each chapter audio folder carries a `voice` marker (`voiceId`
  + sample rate). A mismatch wipes that chapter so the new voice
  regenerates it — stale-voice replay is impossible now, including
  the custom-voice-remove fallback path and engine updates (old
  shelves pay one regeneration per chapter, then are protected).
- `ReaderController` takes a required `voiceId` supplier (wired to
  the current voice in `AppServices`); test helper updated.
- Regression test: same voice reuses cache (0 re-spoken), new
  voice regenerates all + marker contents asserted.
- No `audioFormat` bump (splitting unchanged; old audio is
  invalidated per-chapter on demand, not wiped globally).
- Verified: `dart analyze` clean; reader suite 29/29; full suite
  green except the 10 golden tests awaiting owner-generated
  masters (pre-existing, unrelated).

### 2026-11-20 — Slim grid tiles + violet status chips (user to verify on device)
- Caption strip removed: tile is pure 2:3 art again (title bar
  overlaps, 3dp dark-blue edge progress, transparent grey ⋯
  top-right). Favourite moved top-left; selection tick sits below
  the kebab so nothing overlaps.
- Status chips: selected chip now uses the primary (violet)
  container, not the muddy amber default.
- Full restart (R). `dart analyze`: 0 errors, 0 warnings.

### 2026-11-20 — Monogram composition fix (user to verify on device)
- Titles-off covers recomposed: art goes full-bleed and quiet
  (45%), monogram centered on top. No more motif/initial collisions.
- Full restart (R). Check with Titles on AND off.

### 2026-11-20 — Round 2 complete: shelf + reader rework banked
- Shelf: status chips, Filter & sort sheet, search, 96dp rows with
  monograms + meta lines, hero/carousel, FAB collapse + padding,
  trash + undo, select mode, list/grid monogram rule.
- Reader: status line + hairline, text fade, collapsible sheet,
  chevron skips + hint, scrubber units + ETA, tonal chip row,
  filled bookmark, 0.24x highlight, line/margin/intensity
  settings, reduce-motion support.
- Full test pass is the owner's: REDESIGN_TESTS.md batches 0-2,
  flutter test, Windows smoke, golden masters.
- `dart analyze`: 0 errors, 0 warnings throughout.

### 2026-11-20 — Round-2 model + covers banked
- Book: favourite, deletedAt/trash (trash excluded from shelf,
  30-day purge, restore), coverFamily/coverSeed (kind-first,
  hash-stable). Compat-tested incl. trash ordering/purge.
- Covers: 20 palettes in 6 families, document motifs, monogram
  path for small sizes, contrast floor test (min 5.36 measured).
- `dart analyze`: 0 errors, 0 warnings.
- 8 groups (Voice & playback, Reading, Appearance, Background
  playback, Smart features, Storage & data, Advanced, Help & about),
  Voices + Trash screens, speed default, AI key status, licences row.
- Trash list is an empty state + TODO until the model lands (P1).
- `dart analyze`: 0 errors, 0 warnings.

### 2026-11-20 — Round-2 tokens: theme aligned, briefs done
- Theme matches spec hexes (light primaries/secondary/tertiary,
  headline 26, label tracking, 8dp chips) + ShelfInsets helper.
- flutter_svg NOT added: needs xml<=7.0.1, EPUB dep untouched.
  Owner call: downgrade xml or drop SVG icons for now.
- docs/covers_brief.md (artist brief), rationale defect map, old
  brief removed.
- `dart analyze`: 0 errors, 0 warnings.

### 2026-11-20 — Batch 2 complete: tests land, smoke fixed
- New `test/widget_cover_test.dart` (determinism, initials,
  kindColor) and `test/reader_text_test.dart` (empty-chapter unit
  regression, utterance mapping, teluguShare) + `test/golden_test.dart`
  shells (masters via `flutter test --update-goldens` on the test
  machine; PNGs stay out of git).
- Smoke test finders fixed for the redesign (add-sheet labels, Voice
  Lab entry + Telugu check, YOUR LIBRARY count).
- `dart analyze`: 0 errors, 0 warnings. Full test pass is the
  owner's: analyze + `flutter test` + smoke on Windows + golden
  masters.

### 2026-11-20 — Batch 2 stream P landed: PDF first-page covers
- pdfrx 2.13.1 (Dart ^3.13-compatible) renders page 1 (~400px) to
  the book's saved cover at import; every touchpoint guarded, so a
  missing/broken PDFium silently keeps generated covers and imports
  never fail on its account.
- Owner gates before trusting it: Windows Dev Mode on, Windows +
  Android builds succeed, fresh PDF import shows art, APK size delta
  checked.
- `dart analyze`: 0 errors, 0 warnings.

### 2026-11-20 — Batch 2 streams N + T + L + O + W landed
- Bottom NavigationBar (Shelf/Add/Settings) with mini-player
  docked above it; shelf Telugu chip (real `b.telugu`).
- Telugu Book flag: detected at import for epub/pdf/photos
  (0.05 share), compat-tested, old shelves read false.
- Lock-screen art from saved covers (file artUri verified
  supported), 10 s rewind pinned; device check is owner's.
- Book index overflow menu; Windows two-pane Reader.
- `dart analyze`: 0 errors, 0 warnings throughout.
- Book index: ⋯ overflow (Rename / generated cover / Remove),
  pops to shelf on Remove.
- Reader: two-pane at ≥840dp (320dp chapter list, phone layout
  untouched, Chapters button hidden on wide).
- `dart analyze`: 0 errors, 0 warnings on both.

### 2026-11-20 — Redesign batch 1 complete: 7 streams (FULL RESTART + test pass)
All `dart analyze` clean (0 errors, 0 warnings), no logic/model
changes except one `onboarded` flag. See REDESIGN_TESTS.md batch 1
for the per-item test list — test everything at once now:
- Add sheet wired to FAB (clipboard chip, Windows wording).
- Book index, Find a book, Add web link + browser, Photos flow,
  Settings regroup + log filters + Copy, Onboarding.
- Deferred as team decisions (defaults kept): plain chip label, no
  index overflow menu, strict TE filter, full-log copy, import
  cycle accepted, no share_plus / package_info yet, material_ui
  migration question parked.

### 2026-11-20 — Both titles + cover-titles switch + 6 new palettes (user to verify on device)
- Grid tiles show both again: in-art title AND overlay bar (bar
  carries the name once first-page covers land). New "Titles on
  covers" switch in Settings > Look and feel hides both at once.
- `BookCover` rebuilds off the setting; shelf listens to settings so
  the toggle applies live.
- 6 new saturated palettes (lime, cyan, goldenrod, tangerine,
  crimson, sky slate): 16 total, beyond pink/white inks.
- `dart analyze lib test`: 0 errors, 0 warnings. Full restart (R).

### 2026-11-20 — Titles back on covers, bar removed (user to verify on device)
- Reverted: grid tiles are pure cover art again (title drawn in the
  safe zone, 4 lines max) + corner ⋯ + dark-blue bottom-edge progress.
  No overlay bar anywhere, so no bar-position disputes. `showTitle`
  removed again.
- App-bar restructure (toolbar under the header) verified compiling.
- FULL restart (R) required — hot reload cannot be trusted across
  these structural edits.
- `dart analyze lib test`: 0 errors, 0 warnings.

### 2026-11-20 — Transparent grid menu + single titles (user to verify on device)
- Grid ⋯ is now bare grey dots in the top-right corner, no scrim, no
  padding. Generated covers take `showTitle: false` in grid so the
  title appears exactly once (in the overlay bar, not doubled in the
  art). Real covers unchanged.
- NOTE: if the filter toolbar / toggle are missing on the phone, the
  running build is stale — hot reload keeps the old build when pressed
  mid-edit or on a compile error. Do a FULL restart (R) after every
  push I announce. From here on I will say explicitly when to reload.
- `dart analyze lib test`: 0 errors, 0 warnings.

### 2026-11-20 — Shelf toolbar, grid menus, one-line titles (user to verify on device)
- The filter row no longer scrolls: fixed toolbar under the app bar,
  filter button (bottom sheet with All + kinds) on the left, grid/list
  toggle on the right. Room to add sort/search there later.
- Every grid tile gets its own top-corner ⋯ menu (Rename, Use
  generated cover when set, Remove) via shared helpers; one-line
  titles so bars stay uniform; progress line is dark blue.
- `dart analyze lib test`: 0 errors, 0 warnings. Hot reload is
  enough — but `git pull` first if your checkout is behind.

### 2026-11-20 — Paperback grid + real-cover plumbing (user to verify on device)
- Grid tiles are paperback 2:3 again (art fills the tile, title bar
  overlaps, progress on the bottom edge). Pull latest + full restart —
  the previous build you ran predates the overlay.
- NEW cover system: `Book.cover` (relative path under
  `<library>/covers/`, backward compatible, compat-tested),
  `Library.coverFile/saveCoverBytes/clearCover`, `BookCover(coverFile:)`
  with corrupt-file fallback. Shelf (Continue/list/grid) and the mini
  player show saved art; list menu has "Use generated cover" to revert.
- EPUB embedded art is extracted at import (cover-image/meta/guide,
  JPEG+PNG magic-checked) — Gutenberg/Standard Ebooks books now show
  real covers. Nothing new to install (uses the existing zip reader).
- PDF first page deliberately NOT built: the bundled PDF lib cannot
  rasterize, and the only renderer (pdfrx 2.13.x) needs Windows
  Developer Mode + a C toolchain + ~20 MB APK, which I cannot verify
  from here. The `Book.cover` path it would use is ready; say the word
  and I'll add it (check Dev Mode first: `start ms-settings:developers`).
- Photo first-photo cover deferred (files stay on disk; needs a small
  follow-up in the photo flow).
- `dart analyze lib test`: 0 errors, 0 warnings. Needs full restart
  (Book model + import flow changed; hot reload is not enough for the
  already-imported books — covers appear on newly imported EPUBs).

### 2026-11-20 — Square overlay grid tiles (user to verify on device)
- Grid tiles are square now: 1:1 cover (`aspect` param on `BookCover`),
  title on an 80% black bar overlapping the bottom, kind icon at its
  right, completion as a 3 dp accent line on the bottom edge only.
  Tiles without a known length sit flush (no reserved gap).
- `dart analyze` on touched files: 0 errors, 0 warnings.
- Hot reload should be enough.

### 2026-11-20 — Shelf: toggle in chip row, sleek square grid (user to verify on device)
- Grid/list toggle moved off the app bar into the scrollable filter
  row (sits after the kind chips).
- Grid tiles go sharp square: square card, square full-bleed cover
  (new `radius` param on `BookCover`), tighter text block. Aspect
  ratio retuned for the slimmer tile.
- `dart analyze` on touched files: 0 errors, 0 warnings.
- Hot reload should be enough.

### 2026-11-20 — Settings tidy + Voice Lab rename + shelf filters/grid (user to verify on device)
- Appearance is a dropdown (the segmented control squeezed labels to
  make room for its tick). Removed the redundant "Narrator voice"
  header above the lab entry.
- Audio Lab is Voice Lab again (old graphic-eq icon back on the shelf
  button, entry, title). File renamed back to `voice_lab_screen.dart`.
- Shelf: kind filter chips (All/Web/EPUB/PDF/Photos) + grid/list
  toggle. Grid tiles: cover, title, kind chip, progress. Telugu chip
  waits on a Book language flag (needs a backward-compatible model
  change + compat test — proposed, not built).
- Perf: `dart analyze` clean (0 errors, 0 warnings). No redundant
  processes found — one AudioPlayer, single-flight TTS isolate,
  bounded isolate jobs. Lag is most likely the debug build over adb;
  try `flutter run --profile` for a realistic feel. Raster caching per
  paragraph added (`RepaintBoundary`) so sentence ticks repaint less.
- Hot reload should be enough (no pubspec/asset changes).

### 2026-11-20 — Audio Lab: all audio in one place (user to verify on device)
- NEW `lib/ui/audio_lab_screen.dart`: Voices (download/select/remove/
  custom HF link), CPU threads, speed benchmark with live playback,
  generated-audio files with a confirm-before-clear dialog. Benchmark
  numbers use the mono face.
- `lib/ui/voice_lab_screen.dart` deleted (merged into Audio Lab).
  Settings keeps a single "Audio Lab" entry; its old voice/thread/
  clear-audio sections are gone (site patterns stay under Storage).
- Entry points rewired: shelf header button (tune icon, "Audio Lab"),
  reader overflow Voice item, VoiceHint button, quick-action voice chip.
- `dart analyze` clean: 0 errors, 0 warnings (remaining hits are
  pre-existing info-level SDK deprecation notices).
- Hot reload should be enough (no pubspec/asset changes).

### 2026-11-20 — Reader pass 2: scrubber, speed sheet, quick actions (user to verify on device)
- Chapter scrubber replaces the thin progress bar: sentence ticks,
  position count, floating preview of the sentence under the thumb while
  dragging; release jumps there. (Time-remaining stays a count — sentence
  durations aren't tracked, and no numbers are invented.)
- NEW `SpeedSheet` (slider 0.5-2.0 + presets, applies instantly) opened
  from the speed chip. Old inline speed chips removed.
- Quick-actions row: speed chip, Aa (text settings), voice chip with
  the current voice name (opens Settings), save-place bookmark button
  with toast. `readerSpeeds` moved to theme tokens (single source for
  chips, sheet, keyboard stepping).
- Not verified by dev (no `flutter analyze` / `flutter test` this round
  per owner request) — hot reload should be enough.

### 2026-11-20 — Widget kit + Reader pass 1 (user to verify on device)
- NEW `lib/ui/widgets/`: code-drawn deterministic `BookCover` (2:3,
  kind-hinted motifs, brief palettes, title safe zone, spine hint;
  `lib/ui/book_cover.dart` removed, shelf migrated), `KindChip`,
  `MiniPlayer` (64 dp, chapter progress, tap opens reader, swipe-down
  pauses + hides, haptic play/pause), `StatusStrip` (ready/buffered,
  preparing, fetching, offline, error — tap opens detail sheet with
  Retry + Playback log), `SentenceParagraph` (amber wash + 3 dp bar on
  the spoken sentence, dim read, full upcoming), `TextSettingsSheet`
  (face, size slider with EN+TE live preview, background swatches).
- Reader: independent background palettes, reader-face + Telugu-aware
  line height (1.8 / +1 sp over 0.2 share), tap-paragraph jump with
  "Jumping…" toast, Back-to-current pill after manual scroll (follow
  realigns at 35%), 72 dp hero play, haptics everywhere, overflow menu
  (Text settings, Voice, continuous, Sleep timer marked coming soon,
  shortcuts, Report a problem), keyboard: Shift+←/→ chapters, ↑/↓
  speed, +/- text size.
- Minimum model change: `ReaderController.bufferedMinutes` getter (new
  code only, no logic touched). Scrubber-with-ticks, SpeedSheet, full
  two-pane Windows layout come next.
- Not verified by dev (no `flutter analyze` / `flutter test` this round
  per owner request) — hot reload should be enough (no pubspec/assets
  changes this time).

### 2026-11-20 — Fix theme compile errors (user reported on device)
- `theme.dart`: `ReaderPalette` const constructor takes `Color`s directly
  (parameters aren't constant expressions); renamed the shadowing
  `scheme` parameter to `base`.
- `theme.dart`: light-mode primary now uses the dark container colour so
  white text on it stays readable (was near-unreadable lavender/white).
- NOTE: `dynamic_color` errors (`package not resolved`,
  `DynamicColorBuilder undefined`) mean `flutter pub get` hasn't run yet
  on that machine — required after the pubspec change, then full restart.

### 2026-11-20 — Design system: Quiet Library at Night (user to verify on device)
- NEW `lib/ui/theme.dart`: Midnight Ink (default), Paper, AMOLED schemes;
  Violet/Ember/Moss accents (primary family only); `AppColors` extension
  (muted text, sentence highlight wash + bar, read-dim); full type scale
  (Fraunces display, Inter UI, Literata/Source Serif/Atkinson/Inter reader
  faces, JetBrains Mono, Noto Telugu fallbacks on everything); spacing /
  radius / motion / touch tokens; reader palettes (Night/Paper/Sepia/
  Sage/True Black); content-kind chip colours.
- 9 bundled OFL faces in `assets/fonts/` (~4.9 MB added to the app;
  see `assets/fonts/OFL.txt`). Gilda Display removed (one turn old,
  nothing depended on it). Semibold+ on variable faces uses platform
  faux-bold — flagged as an open question.
- `Settings`: `theme` replaced by `appearance` (system/dark/light/amoled,
  default dark), `accent`, `dynamicColor` (off default; needs
  `dynamic_color` package, added to pubspec), `readerFont`,
  `readerBackground`. Old installs migrate to defaults silently.
- Settings gets Look & feel (mode segmented, accent chips, Material You
  toggle) + Reading (face dropdown, background chips) sections;
  `AudiobookApp` rebuilds via DynamicColorBuilder + ListenableBuilder
  (AMOLED ignores dynamic colour to keep true blacks).
- Docs: `docs/design-rationale.md` (personas, journeys, IA);
  `docs/cover-brief.md` (26 motifs, 10 palettes, empty states, icon);
  `assets/covers/README.md` (resolution order, determinism, recolour
  convention). Generated covers stay code-drawn until SVGs exist —
  `flutter_svg` deliberately NOT added yet.
- Replaces the Catppuccin set from the previous turn (Mocha/Macchiato/
  Frappé/Latte removed) per the design brief; Paper kept as the light
  theme, Gilda replaced by Fraunces.
- Not verified by dev (no `flutter analyze` / `flutter test` this round
  per owner request). Needs full restart (new fonts + new dependency:
  run `flutter pub get` then relaunch).

### 2026-11-20 — Home header fix + library count (user to verify on device)
- `LibraryScreen`: `SliverAppBar.large` → pinned single-row `SliverAppBar`,
  so the Audiobook title sits left on the same row as the Voice Lab and
  Settings icons instead of dropping below them. "Your library" section
  now shows the book count.
- Not verified by dev (no `flutter analyze` / `flutter test` this round
  per owner request) — hot reload is enough for this one.

### 2026-11-20 — Catppuccin themes + Gilda Display titles (user to verify on device)
- New look: 5 themes in `lib/ui/theme.dart` — Catppuccin Mocha (default),
  Macchiato, Frappé, Latte, plus the original warm Paper (still follows
  day/night). Official Catppuccin palette values; mauve primary, pink
  secondary, teal tertiary.
- Titles (app bar, headlines, book/cover/reader headings) now use the
  slender Gilda Display face, bundled at `assets/fonts/` (OFL) and
  declared in `pubspec.yaml`. Body/reading text stays platform serif so
  Telugu and other scripts keep system fallback.
- `Settings.theme` persisted in `settings.json` (defaults to mocha;
  unknown ids fall back in `themeFor`); new "Look and feel" picker in
  Settings; `AudiobookApp` rebuilds on theme change via `ListenableBuilder`.
- Not verified by dev (no `flutter analyze` / `flutter test` this round
  per owner request) — needs a full restart on the phone (new font
  asset), then eyes-on check of all 5 themes.

### 2026-11-20 — Fix #4: empty chapter / empty book crashes
- `lib/reader/chapter_source.dart`: `load()` returns `null` for negative
  indices (empty web book at index 0 previously recursed into
  `chapters[-1]` → `RangeError`); `_download()` throws the user-readable
  `NoStoryFoundError` when extraction yields zero chapters instead of a raw
  `StateError` from `chapters.first`.
- `lib/reader/reader_controller.dart`: `_produce()` no longer clamps into an
  empty utterance list (empty chapters are skipped; a fully empty book ends
  as `finished` instead of `error` with a `RangeError` message).
- `lib/library/library.dart`: `Book.host` returns `''` for books with no
  chapters instead of throwing on `chapters.first`.
- Tests: new `empty content (#4)` group in
  `test/reader_controller_test.dart` (empty web book finishes cleanly,
  untitled empty chapter is skipped, `host` is `''`).
- Verified with `flutter analyze` and `flutter test`.

## 2026-11-20 — Harden `.gitignore`
- Added root-level safety-net rules: machine-local files
  (`android/local.properties`, `key.properties`), keystores
  (`*.keystore`, `*.jks`), env/secret files, downloaded voice models
  (`/voices/`, `*.onnx`, `*.onnx.json`, `*.tar.bz2`, `/test-assets/`),
  release artifacts (`*.apk`, `*.aab`), `.flutter-plugins`, `Thumbs.db`.
- Shipped `assets/espeak-ng-data-en.zip` stays tracked (verified).
- Reverted unrelated local drift uncommitted in the tree
  (machine-specific gradle wrapper path, `kotlin.incremental`,
  `pubspec.lock` transitive drift, Windows generated line-endings).

## 2026-11-20 — Major-release audit → GitHub issues #1–#23
- Audited reader/playback, TTS/voices, web ingest + find-a-book,
  EPUB/PDF/photo-OCR imports, and app foundation in parallel.
- Filed 23 prioritised issues: 14× `P0-blocker`, 8× `P1`, 1× `P2-roadmap`
  (+ `release` label where it applies). Each has file:line refs, fix
  direction, and acceptance checkboxes.

## 2026-11-19 — Rewrite `README.md`
- Replaced the Flutter template stub with a real project README: badges,
  feature tables, quick-start commands, reading-pipeline overview, folder
  map, on-disk layout, roadmap to 1.0, and pre-distribution warnings
  (licensing, debug signing, arm64-only, vendor-dependent background play).
