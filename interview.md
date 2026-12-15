# Interview Guide: LN Audiobook, an on-device audiobook reader with voice cloning and multi-provider AI

A study guide for defending this project in a technical interview: mobile/Flutter, concurrency, audio and ML inference, caching, security, testing, system design and behavioural questions.
Everything here is **true to what was built and measured**, with the number and where it comes from. Where something was **not** done or **not verified**, the guide says so. An honest "not built, here is why and what I would do" beats a confident guess, and this project gives you plenty of real material for it.

**Up to date with:** release 0.8.0+19 (tag `v0.8.0`), reviewed 2026-12-15. Companion files: **[`UNDERSTANDING_THE_PROJECT.md`](UNDERSTANDING_THE_PROJECT.md)** (a plain-language tour for newcomers: read it first if the project is new to you), `AGENTS.md` (rules and folder map), `PRODUCT.md`, `HANDOFF.md`, `changelog.md`, `docs/*.md`.
Section numbers here are referred to from that file (§12 = the numbers, §13 = the don'ts).

---

## How to use this guide

| Pass | Read | Goal | Done when |
|---|---|---|---|
| **1. The story** | §0 pitches, §1 map, §2 whiteboard | tell the whole project in 2 minutes without notes | you can state each stage's problem and result in one sentence |
| **2. The depth** | §3 to §10 | answer "why?" for every decision, including the alternative you rejected | you can explain any decision and its trade-off |
| **3. The pressure** | §11 hard questions, §12 numbers, §13 don'ts, §14 self-test | survive follow-ups and traps | you score 80%+ on §14 out loud |

**The frame to carry into every answer:** *A listening app lives or dies on not stopping and not surprising the user. So I made speech a **pre-generated, cached playlist** (exact resume, normal lock-screen controls), kept every slow job **off the UI thread**, made every book **open on an index and never autoplay**, kept AI **optional, constrained and swappable**, and was strict about saying what is verified on a real phone and what is only verified on Windows and in unit tests.*

---

## 0. The pitches

### 30 seconds
> LN Audiobook is a Flutter app for Android and Windows that reads web novels, EPUBs, PDFs and photographed pages aloud using a neural voice that runs entirely on the device. It generates speech sentence by sentence a few minutes ahead, caches each sentence as audio so resume is exact and screen-off playback works, and can even clone a voice from a short recording. An optional, provider-independent AI layer (seven providers, bring your own key, no backend) helps find story text on odd websites and read text from photos. It is a personal side-loaded project of about 26,000 lines of Dart with 54 test files.

### 2 minutes: add, in this order
1. **Problem:** commuters want long web fiction as audio, offline-capable, in their own choice of voice, without paying per character to a cloud TTS service.
2. **Core design:** `Library`/`Book` → `ChapterSource` → `LoadedChapter` (paragraphs → sentences → speech units) → `ReaderController` produces one WAV per unit in a background isolate → one `AudioPlayer` plays the growing playlist. Position is the player index, so resume is exact.
3. **Content intake:** web novels (saved site recipe → AI picks blocks → offline heuristic), chapter-index discovery, EPUB, text PDF, photos with OCR (ML Kit offline or an AI vision model), and Find-a-book across sources.
4. **Voices:** five engine families through `sherpa_onnx` (Piper, Supertonic, Kokoro, Kitten, Pocket), downloaded on demand, plus voice cloning with Pocket from the user's own recording.
5. **AI layer:** one `AiService` interface, one adapter per provider, per-feature overrides and capability checks, keys only in secure storage.
6. **Honest end:** most later features are verified on Windows and by tests, **not on a phone**; release signing is the debug key; ten golden tests have no baseline images.

### 5-minute version ("walk me through your project")
Problem and constraints (1 min) → the pre-generated sentence playlist and why (1 min) → the reading pipeline and the producer loop (1 min) → voices, cloning and what went wrong with garbled output (1 min) → AI layer and security, then what is and is not verified (1 min).

### If they hand you a whiteboard
Draw the journey in §2 left to right. Then draw the one box people forget: the **isolate boundary** between the UI and the TTS worker. Say out loud: *the UI thread never synthesises audio.*

---

## 1. Project map: what was built, in order

| Release | What it added | Evidence |
|---|---|---|
| 0.1 to 0.4 | Core reader, voices, web novels, EPUB/PDF, bookmarks, retry and idle release | `reader_controller_test.dart`, `library_compat_test.dart` guards 0.4.0 shelves |
| 0.5.0 | Photos to audio, Find a book (lightnovel.to plus free libraries) | `photo_ocr_test`, `book_search_test`; live-checked on Windows only |
| 0.5.1 to 0.5.2 | Design system ("Quiet Library at Night"), shelf grid, covers, hardening fixes #3 to #12, new icon | changelog, `golden_test.dart` |
| 0.6.0 | Screen-off playback setting, multi-engine voices (Kitten, Pocket group), Settings regroup, web-novel chapter index | `tts_engines_test`, `toc_discoverer_test`, `settings_background_test` |
| 0.7.0 | Voice cloning, custom fonts and typography, reader redesign | `clone_*` tests, `font_validation_test`, `reader_typography_test` |
| 0.7.1 | MP3 voice samples (pure-Dart decoder); every book opens on an index, no autoplay | `audio_decode_test`, `index_first_test` |
| 0.7.2 | Clone audio fixes (runaway output, limiter, stereo, cache); Go to/Current buttons side by side | `clone_quality_test`, `wav_integrity_test`, `engine_fingerprint_test`, `chapter_index_list_test` |
| 0.8.0 | Multi-provider AI (Claude, OpenAI, Gemini, DeepSeek, OpenRouter, Groq, Mistral) | `ai_providers_test`, `ai_settings_test`, `ai_providers_screen_test` |

Each release after 0.5.2 was built by parallel sessions in separate git worktrees and merged locally, with the changelog recording a "not device-tested" list every time.

---

## 2. The data flow (the whiteboard)

```
 [ Add book ] --> Library/Book/ChapterRef (JSON shelf)
                         |
                  ChapterSource.load  --cache hit--> chapter_N.json
                         | miss (web)
              fetch -> (hidden browser fallback) -> extract story text
              recipe -> AI block picker -> offline heuristic
                         |
                  LoadedChapter.build: paragraphs -> sentences -> speech units + pauses
                         |
        ========== isolate boundary (UI thread never synthesises) ==========
                         |
              ReaderController._produce  --TtsEngine (sherpa_onnx)--> WAV per unit
                         |   loudness normalise, write .tmp then rename
                         v
              ONE AudioPlayer playlist  --index events--> saved position, highlight,
                                                          notification, sleep timer
```

---

## 3. Core design decisions and the trade-off for each

| Decision | Why | What it costs | Alternative rejected |
|---|---|---|---|
| **Pre-generate sentence WAVs, play as a playlist** | Exact resume (position = index), working lock-screen and notification, tolerant of a slow voice because it runs minutes ahead | Disk churn; needs an `audioFormat` version; cache invalidation; look-ahead window | Live streaming TTS: no stable resume points, stutters on slow voices |
| **TTS in a background isolate** | UI stays smooth; a crashed engine can be supervised and restarted | Message passing; must not capture big closures in `Isolate.run` (a past voice-install crash) | Synthesising on the UI isolate |
| **Voices downloaded, not bundled** | APK stays ~71 MB (only 0.5 MB pronunciation data ships) | First run needs network and 61 to 150 MB per voice | Bundling models |
| **Singleton `AppServices` + `ChangeNotifier`** | Small app; fewer moving parts; fakes injected where it matters (`ReaderController`, `AudioOut`) | Screens reach a global; harder to isolate widgets (the AI screen needed optional injected `settings`/`ai` to be testable) | Riverpod/Bloc: more structure than needed |
| **Index first, never autoplay** | Surprise audio is the worst failure of a listening app (rule 0); one screen for all book kinds | Extra tap | Opening straight into the reader |
| **One `AudioPlayer`** | `just_audio_background` allows only one | Everything shares it; careful ownership | Second player for previews |
| **AI returns block numbers and links only** | A model can never alter or invent the story text (rule 6); cheap model suffices | Less flexible than "ask the model for the text" | Letting the model transcribe |
| **Provider-specific adapters, not one OpenAI-compatible client** | Auth headers, token parameters, JSON-mode, image limits, search tools and error codes genuinely differ | More code per provider | A single generic client with a base URL |
| **Atomic file writes (`.tmp` then rename)** | A crash mid-write cannot corrupt `library.json` | Windows rename races ("Access denied") show up as test flakiness | Writing in place |
| **Pure logic separate from Flutter/IO** | Most logic unit-tests without a device | Interfaces to maintain (`AudioOut`, `ChapterSource`, `SpeechSynth`, `BookSource`, `PageReader`) | Testing only through the UI |

---

## 4. The reading engine (`lib/reader/`, the part to know cold)

- **`ReaderController`** owns the producer loop: it looks ahead (about 8 minutes of audio), synthesises each utterance, normalises loudness, writes the WAV, appends to the playlist. It also does retry with backoff, a stall re-check, idle release (the engine is released after about 20 minutes of idle), position tracking and status.
- **Position is derived from the player index**, so saving it is cheap and resume is exact.
- **Look-ahead and pruning:** audio for chapters −1 to +3 of the current book is kept; other books' audio is deleted (`pruneAudio`).
- **Format version:** `Library.audioFormat` invalidates all cached audio when speech text changes. Mismatch means old audio is deleted rather than misaligned.
- **Background play:** a foreground media service stays up while paused, plus a wake lock and a battery-exemption card. The setting "Keep playing with the screen off" (default on) can switch this off: on app hide `pauseForBackground()` pauses and saves the position.
- **Sleep timer and stats** exist (`sleep_sheet.dart`, `listening_stats.dart`).
- **What is unknown:** whether stops are *fully* solved on every phone vendor. The playback log exists because they were a recurring problem.

---

## 5. Content intake

- **Web novels:** `chapter_extractor` ladder: saved per-site recipe (no AI call on later chapters) → AI picks block numbers → offline heuristic. A headless WebView fetcher handles bot-protected sites; a visible in-app browser lets the user pass a check by hand. `toc_discoverer` reads a novel's full chapter list when it can; `Library.applyToc` merges it append-only. **Untested against live sites on a phone.**
- **EPUB:** versions 2 and 3 tables of contents. **PDF:** text PDFs only (headers/footers stripped; chapters from bookmarks, printed TOC, headings or page ranges). **Scanned PDFs are rejected with a clear error.**
- **Photos:** ML Kit offline (Latin only, Android) or an AI vision model (any language, including Telugu; costs money). Text rebuild logic is unit-tested; the camera and OCR paths are **not device-verified**.
- **Find a book:** lightnovel.to first (read online), then Standard Ebooks, Project Gutenberg, Wikisource; optional AI web search. Sends a descriptive user agent (Wikimedia asks for one). **The licensing/terms of lightnovel.to were not assessed.**

---

## 6. Voices and cloning

- **Engines:** Piper, Supertonic, Kokoro, Kitten, Pocket via `sherpa_onnx` 1.13.8 (pinned). Catalogue: Alan, Norman (Piper en); Sam, Ava (Supertonic); Michael (Kokoro); four Kitten voices; three Telugu Piper voices. Custom voices from a Hugging Face link.
- **Cloning:** only Pocket can clone. A recording becomes a reference clip (mono, 24 kHz, trimmed, normalised). WAV and MPEG-1 MP3 are accepted (pure-Dart decoder `glint_audio_pure`, pinned); MPEG-2/2.5, M4A/AAC and files over 5 minutes are refused, and decoding stops at the first 60 s. Profile ids look like `clone-<8 hex>-<12 hex hash>`, so changing the sample changes the id and the audio cache.
- **The garbled-audio story (good behavioural material):** the user reported garbled clones on the phone. It could **not** be reproduced on Windows. Instead of guessing, four measured defects were fixed: (1) Pocket sometimes ran away to about 38 s on very short lines, and an old guard cut it to 2.6 s of babble and cached it; now generation is capped natively and retried; (2) the loudness limiter distorted clones, so clones now fit peaks while presets are unchanged; (3) out-of-phase stereo averaged to silence, so it falls back to the louder channel; (4) truncated or wrong-rate cached WAVs were reused, so they are now regenerated. Noise reduction was added for new imports.
- **What remains:** the phone cause is unidentified (Android arm64 numerics of the model are a suspect); reverberant references are still worse; the MP3-vs-WAV comparison was not done (no MP3 encoder available); the MP3 decoder is unvalidated on real speech. A five-line listening script is at the end of `docs/voice-cloning.md`.

---

## 7. The AI layer and security

- **Shape:** `AiService` (generate text, structured JSON, streaming where supported) → `AiProvider` adapters → `AiRegistry`; `AiConfig` holds the active provider, model per provider and per-feature overrides; `AiKeyStore` wraps `flutter_secure_storage`.
- **Capabilities are honest:** a provider is never given a feature it lacks (DeepSeek has no vision or search; only some Groq models read images; Mistral and Groq have no search here). The UI greys out invalid choices with the reason, and a feature validates the model's capabilities before accepting it.
- **Errors are typed and readable:** rejected key, no credit, rate limit, model unavailable, network failure, malformed reply. Keys are scrubbed from error text and logs; tests assert that.
- **Migration:** the old Claude key stays under `anthropic_api_key`; Claude stays active with the same defaults (Haiku for chapter finding, Opus for photo reading and search). Old `settings.json` loads unchanged.
- **Privacy:** no LN Audiobook backend or account; requests go from the device straight to the chosen provider; the screen says plainly that content is sent there; a "delete all keys" action exists. A previous version pre-filled the full key in a text field; the audit found and removed that.
- **Not verified:** no provider was called with a real key; adapters follow documented API shapes, tested against a fake HTTP client.

---

## 8. Testing strategy

- **54 test files:** pure logic with fakes (`FakeOut`, `FakeSynth`), widget tests, golden tests, and gated tests (`AUDITION=1`, `VOICE_TEST_DIR`). Smoke tests in `integration_test/` run on Windows and some hit the real network.
- **Current baseline:** about 539 passed, 27 skipped, **10 failed**. All 10 are `golden_test.dart`, failing because baseline images were never committed. They are not regressions, but they are also **not coverage**: say so.
- **A known flake:** one `reader_controller_test` case occasionally fails only in the full run with a Windows rename "Access denied"; it passes alone. Cause: file-system timing under load. Fix idea: retry the rename or use a unique temp directory per test.
- **Phone-only behaviour cannot be tested on Windows:** background play, share intent, ML Kit, camera.
- **Static analysis:** `flutter analyze` reports 25 pre-existing notes, no errors. The earlier "clean" claim in `AGENTS.md` was stale and was corrected.

---

## 9. Reliability and hardening (fixes #3 to #12, 0.5.1)

Voice-keyed audio cache (switching voice no longer plays the old voice's audio); atomic writes and corrupt-file tolerance; wider retries, awaited play and stale-index fallback; next-link safety (loops and bad targets); a TTS engine supervisor that restarts the worker; a verifying voice installer; custom Hugging Face voice round-trip and detection; photo/EPUB/PDF import hardening; empty-chapter and empty-book crash fixes. Each is described in `changelog.md` with "user to verify on device".

---

## 10. Build, release and platform notes

- **Stack:** Flutter (Dart `^3.13.4`), Material, `flutter_lints`; Android Kotlin 2.4.0, AGP 9.1.0, Java 17; Windows stock runner.
- **Android:** arm64 only (x86 emulators and 32-bit phones cannot run release APKs); `keep.xml` must be kept or release builds strip notification icons and background playback dies; ML Kit `-dontwarn` rules in `proguard-rules.pro`.
- **Signing:** release builds use the **debug key** (changing it would break in-place updates on existing installs; a real keystore is a to-do).
- **Pinned on purpose:** `flutter_inappwebview` 6.2.0-beta.3, `sherpa_onnx`, `just_audio*`, `glint_audio_pure`. A `dynamic_color` 2.x upgrade broke the build and was reverted.
- **Not committed:** `release/` (about 400 MB of APKs), `build/`, voice models, keys.
- **Versions:** semver tags `v0.5.0` to `v0.8.0`; build number increments each release.

---

## 11. Hard questions, with honest answers

1. **Why not stream the speech?** Resume precision and lock-screen controls come free with a playlist of files; a slow voice stays ahead of the listener. The cost is disk, handled by pruning and the format version.
2. **How do you know it works on a phone?** For much of it, I do not. Core playback was used on a phone in earlier versions; later features are verified on Windows and in tests and are labelled "awaiting device verification". I would run the changelog's device checklist first.
3. **Why are 10 tests failing?** Golden baselines were never committed. They are not regressions. The honest fix is to generate and commit the baselines or delete the tests; leaving them failing hides real failures.
4. **What was the hardest bug?** Garbled cloned audio: unreproducible, so I measured instead of guessing and fixed four real defects; the phone cause is still unidentified.
5. **How do you stop the AI altering a book?** It only returns block numbers and links; the text always comes from the page. Rule 6.
6. **Why a separate adapter per provider?** "OpenAI-compatible" differs in token parameter names, JSON modes, vision limits, search tools and error codes. One generic client would be wrong in subtle ways.
7. **How are keys protected?** Secure storage only (Android Keystore-backed; platform secure storage on Windows), never in `settings.json` or logs, masked in the UI, scrubbed from errors, deletable.
8. **What if a provider is down or the key is wrong?** A typed error with a plain message; every AI feature has an offline fallback, so the app still works.
9. **What would you do with another week?** Device-verify screen-off playback and cloning; commit golden baselines; real keystore and package name; CI running analyze and test; offline whole-novel download; live-test each provider.
10. **Is it legal to distribute?** Not assessed. Site terms (lightnovel.to) and Hugging Face model licences were not checked; that decides any public release.
11. **Why `ChangeNotifier` and a singleton?** Small single-developer app; the seams that matter (`AudioOut`, `SpeechSynth`, `ChapterSource`) are interfaces, so tests do not need DI everywhere.
12. **What is your test flake and what causes it?** Windows file-rename race under parallel load; passes alone.

---

## 12. The numbers (and where each comes from)

| Fact | Value | Source |
|---|---|---|
| Dart code | about 26,100 lines, 110 files under `lib/` (UI 11,759 lines, 40 files; AI 2,437 lines, 14 files) | line count at 0.8.0 |
| Tests | 54 files; about 539 passed, 27 skipped, 10 failed (golden) | full run at 0.8.0 |
| Analyzer | 25 notes, no errors | `flutter analyze` at 0.8.0 |
| Commits / tags | 72 commits; tags `v0.5.0` to `v0.8.0` | git |
| APK size | 71.7 MB (arm64, debug-signed) | build output |
| Michael (Kokoro) speed on a PC | about 0.66 real-time factor with 4 threads, first sentence about 3.3 s | `HANDOFF.md` benchmark |
| Look-ahead | about 8 minutes of audio; idle release about 20 minutes | `reader_controller.dart`, `HANDOFF.md` |
| Cloning intelligibility (Windows, Whisper tiny.en word error) | clean-reference clones 7.5% (Alan) and 10% (Norman) vs Piper reading the same lines 4% and 11%; reverberant references 31 to 41% vs 9 to 18% for clean ones | clone-audio session, `docs/voice-cloning.md` |
| Runaway Pocket output | about 38 s on very short lines before the fix | clone-audio session |
| Cloning limits | MPEG-1 MP3 and WAV; refuse over 5 minutes; decode first 60 s | `audio_decode.dart` |
| Photo OCR cost (Claude) | roughly 2 to 3 US cents per page (older Opus figure; varies by provider now) | `docs/photos-and-book-search-plan.md` |
| Providers | 7; models per provider fetched live with built-in fallback | `lib/ai/providers/` |

---

## 13. Things never to say (and what to say instead)

- Do not say "it works on Android" without qualifying what you ran. Say: "core playback was used on a phone; features since 0.6.0 are verified on Windows and by tests and flagged for device checks."
- Do not say "all tests pass". Say: "all but ten golden tests, which lack baseline images."
- Do not say "the AI features are tested with all seven providers". Say: "adapters are tested against fake responses; none was called with a real key yet."
- Do not say "the cloning is fixed". Say: "four measured defects are fixed; the phone-specific cause was not reproduced."
- Do not call it production-ready or store-ready (debug signing, placeholder app id, licences unchecked).
- Do not claim the app has no network use. It talks to Hugging Face, the reading and library sites, and your chosen AI provider.

---

## 14. Self-test (answer out loud)

1. Why is resume exact? *(position is the player index of pre-generated sentence files)*
2. What does bumping `Library.audioFormat` do and when must you do it?
3. Why one `AudioPlayer`?
4. Name the three steps of the web-text ladder and which needs a key.
5. What is the isolate boundary and what runs behind it?
6. Why is index-first a rule, not a nicety?
7. What can the AI return, and what can it never return?
8. Which engine can clone, and what files can you clone from?
9. List the four fixed cloning defects.
10. Why are there separate adapters for OpenAI-style providers?
11. How is a key kept out of logs and error messages?
12. Why do ten tests fail and why is that still a problem?
13. What changes about the app if the user turns "Keep playing with the screen off" off?
14. What is unverified about 0.8.0?
15. Why was the old Claude key not re-requested after migration?

If you cannot answer 12 of 15 without notes, re-read §3, §6, §7 and §13.
