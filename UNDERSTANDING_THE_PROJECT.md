# Understanding LN Audiobook: a tour for a complete newcomer

You do not need to know Flutter, text-to-speech or this codebase to use this file. It explains what the app is, how a book travels through it, where everything lives, and how to run, change and test it.

**Read this first, then [`interview.md`](interview.md).** This file answers *"what is it and how does it fit together?"*. `interview.md` answers *"how do I defend each decision, with numbers, under questioning?"*. They cover the same ground from two directions and link to each other. Other files in the repo:

| File | What it is for |
|---|---|
| `README.md` | Front page: features, quick start, AI provider setup |
| `PRODUCT.md` | What the product does and its status per feature |
| `AGENTS.md` | The binding rules and folder map for anyone (human or AI) changing code |
| `HANDOFF.md` | Snapshot of what was verified, what was not, and open questions |
| `changelog.md` | What changed in each release, newest first, including "not verified" lists |
| `docs/*.md` | Deep dives: voice engines, cloning, typography, index-first, AI audit, design |

**Up to date with:** release 0.8.0+19 (tag `v0.8.0`), reviewed 2026-12-15.

---

## 1. What the app is, in plain words

LN Audiobook ("Audiobook" on the phone) is a personal app that **reads books aloud using a voice that runs on your own device**. There is no cloud voice, no account and no server of ours. You give it a book from one of four places, and it speaks it, sentence by sentence, a few minutes ahead of where you are listening:

1. **A web novel**: paste a chapter link (or search by name); the app finds the story text on the page and follows "next chapter" as you listen.
2. **An EPUB or a PDF** file.
3. **Photos of printed pages**: the app reads the text from the pictures (OCR), you correct it, and it becomes a book.
4. **Find a book**: type a title; the app searches reading sites and free libraries.

It runs on **Android phones** (the main target) and **Windows** (used for development and as a second target). Nothing is in a store; it is installed by copying an APK.

"Light novel" (LN) is the genre it was built for: long serialised web fiction where you want to listen on a commute with the screen off.

---

## 2. The five ideas that explain most of the design

1. **Speak ahead, store sentences as audio files.** The app does not stream speech live. It turns each sentence into a small WAV file on disk a few minutes ahead of the listener and feeds them to a normal audio player as a playlist. Result: exact resume points, working lock-screen and notification controls, and no stutter if the voice is slow. Cost: disk space, which is cleaned up automatically.
2. **Everything slow runs off the main thread.** Speech synthesis runs in a background *isolate* (Dart's version of a separate worker), so the screen never freezes.
3. **Open on the index, never play by surprise.** Every book, whatever its kind, opens on a chapter list. Only pressing play starts narration.
4. **AI is optional and constrained.** The app works fully without any AI key. If you add one, it can help find the story on a strange website, read text from photos in any language, or search for books. The AI is only ever allowed to return *block numbers and links*, never story text, and every AI feature has an offline fallback.
5. **Local-first and private.** Keys are in the phone's secure storage; requests go straight from your device to the provider you chose; the app has no backend.

---

## 3. A book's journey, step by step

Follow one chapter from tap to sound. File names are in `lib/`.

```
Add a book
   |  (web link / EPUB / PDF / photos / Find a book)
   v
Library + Book + ChapterRef            library/library.dart   (the shelf, saved as JSON)
   |
   v
ChapterSource.load                     reader/chapter_source.dart
   |  cached on disk?  yes -> use it
   |  no (web book) -> fetch page -> extract story text
   |       web/page_fetcher, web/browser_fetcher (hidden browser for bot-protected sites)
   |       web/chapter_extractor: saved site recipe -> AI picks blocks -> offline heuristic
   v
LoadedChapter.build                    reader/utterances.dart + text/
   |  paragraphs -> sentences -> "speech units" with pauses
   |  numbers and abbreviations are spoken out (text/numbers.dart)
   v
ReaderController._produce              reader/reader_controller.dart  (the heart of the app)
   |  for each unit: TtsEngine makes audio  (tts/tts_engine.dart, in an isolate)
   |  loudness is evened out (audio/loudness.dart)
   |  saved as library/audio/<book>/ch_N/s_00000.wav
   |  appended to the player's playlist
   v
AudioPlayer (just_audio)               reader/audio_out.dart
   |  index events -> saved position, highlighted sentence, notification
   v
You hear it. Close the app, reopen: it resumes at the same sentence.
```

Why the cache has a version number: if the code that splits text into sentences changes, old saved WAVs would no longer line up with the new sentences. `Library.audioFormat` is that version; bump it on any change that alters what is spoken, and old audio is deleted automatically.

---

## 4. Map of the code

All app code is in `lib/` (about 26,000 lines in 110 files). Tests are in `test/` (54 files). Read a folder's top-of-file comment before its code: each file starts with a doc comment saying why it exists.

| Folder | In one sentence | Start with |
|---|---|---|
| `lib/main.dart`, `app.dart` | Start-up; picks the audio backend per platform; app-level lifecycle (pause when the screen hides, if the setting says so) | `main.dart` |
| `lib/services/` | The wiring: `AppServices` (the one global object that holds everything), settings, voices, playback log, share intents, listening stats | `app_services.dart` |
| `lib/library/` | The shelf: `Book`, `ChapterRef`, kinds (web, epub, pdf, photos), chapter cache, audio folders, `audioFormat` | `library.dart` |
| `lib/reader/` | Turning chapters into sentences and playing them: the producer loop, retry, look-ahead, the player interface, custom fonts | `reader_controller.dart` |
| `lib/tts/` | Voices and engines: catalogue, download and install, the isolate worker, voice cloning profiles and safety checks | `voice_catalog.dart`, `tts_engine.dart` |
| `lib/audio/` | WAV reading/writing, loudness, decoding MP3/WAV samples for cloning, noise reduction, speech checks | `wav.dart`, `loudness.dart` |
| `lib/text/` | Sentence splitting, spoken numbers, Telugu handling | `sentences.dart` |
| `lib/web/` | Web novels: fetching, finding the story text, chapter index discovery, site recipes, splitting one page into chapters | `chapter_extractor.dart`, `toc_discoverer.dart` |
| `lib/books/` | EPUB, PDF, and photo import; OCR | `importer.dart`, `page_reader.dart` |
| `lib/search/` | Find a book: sources, downloading, AI web search | `book_search.dart` |
| `lib/ai/` | The provider-independent AI layer (see section 6) | `ai_service.dart`, `registry.dart` |
| `lib/ui/` | One file per screen, plus `theme.dart` and `widgets/` | `library_screen.dart`, `reader_screen.dart` |
| `lib/bench/` | The speed benchmark behind Voice Lab | |
| `android/`, `windows/` | Platform runners. Android has a Kotlin `MainActivity` for share-intent and system calls, and shrinker rules that must be kept | `android/app/src/main/res/raw/keep.xml` |
| `assets/` | Only the small English pronunciation data; voices are downloaded, not bundled | |
| `docs/` | Design notes, audits, listening scripts | `tts-engines.md`, `voice-cloning.md` |
| `tool/` | Small helper scripts (for example the MP3 fixture generator) | |
| `release/` | Built APKs and Windows folders. **Git-ignored**; never commit it | |

### Data the app keeps on the device
`settings.json`, `site_recipes.json`, `playback_log.txt`, `voices/` (downloaded voice models), `voice_clones/` (your cloned-voice samples), `library/library.json` (the shelf), `library/books/<id>/chapter_N.json` (cached text), `library/audio/` (generated WAVs). API keys are **not** in `settings.json`; they are in the platform's secure storage.

---

## 5. Voices and engines

A **voice** is a downloaded model file. An **engine** is the program family that runs it. The app supports five engine families, all through `sherpa_onnx`:

| Engine | Voices in the catalogue | Notes |
|---|---|---|
| Piper | Alan, Norman (English); Padmavathi, Maya, Venkatesh (Telugu) | Small, fast, the workhorse |
| Supertonic | Sam, Ava | Newer, natural |
| Kokoro | Michael | High quality, slow to start on phones |
| Kitten | Finn, Jude, Wren, Finn (Mini) | Very small |
| Pocket | cloned voices only | The one that can imitate a voice from a recording |

You can also paste a Hugging Face link to install any compatible voice ("custom voice").

**Voice cloning** (Settings, Voice management): give the app a recording (WAV or MPEG-1 MP3) of someone speaking; it cleans and trims it into a reference clip and Pocket speaks new text in that voice. Several protections exist because early versions produced garbled output: generation is capped and retried if it runs away, the loudness limiter is gentler for clones, stereo files are handled, and bad cached files are regenerated. See `docs/voice-cloning.md`, including a five-line listening script to judge quality yourself. **Cloning has been measured on Windows but not verified by ear on a phone.**

---

## 6. The AI layer (new in 0.8.0)

Before 0.8.0 the app could only use Anthropic's Claude. Now `lib/ai/` is a small framework:

- `ai_service.dart`: the interface every feature calls (generate text, structured JSON, streaming where supported).
- `ai_provider.dart` and `providers/`: **one adapter per provider** (Claude, OpenAI, Gemini, DeepSeek, OpenRouter, Groq, Mistral). Each adapter owns its authentication header, its token-limit parameter, its JSON/schema support, its image limits, its web-search method, its error codes and its model-list call. They are deliberately **not** merged just because several claim to be "OpenAI-compatible".
- `ai_types.dart`: capabilities (vision, JSON schema, web search...) and typed errors with plain-English messages (bad key, no credit, rate limit, model unavailable, network, malformed reply).
- `key_store.dart`: keys live in secure storage only; a masking and redaction helper keeps them out of logs and error text.
- `ai_config.dart`: which provider is active, the model per provider, and **per-feature overrides**.
- `registry.dart`: the list of providers; adding one later means writing one adapter and registering it.

Three features use it: **chapter finding**, **photo page reading (OCR)** and **web search**. A feature will only accept a model that has the capability it needs (for example photo reading needs vision).

Existing Claude users keep their key where it was, with Claude active; nothing to re-enter. See `docs/AUDIT-ai-providers.md` for what the code looked like before.

**Honest status:** the adapters follow each provider's documented API and are tested against fake HTTP responses. **No provider has been called with a real key yet**, so model IDs and capability guesses may need adjusting.

---

## 7. The screens, in the order a user meets them

1. **Onboarding / voice pick**: choose and download a first voice.
2. **Library (shelf)**: your books as a list or grid, with generated covers; Add button.
3. **Add**: Find a book, Add web link, Import PDF or EPUB, Photos of pages.
4. **Book index** (`book_index_screen.dart`): the chapter list for every kind of book, with Resume, Go to..., Current, and Refresh for web novels.
5. **Reader** (`reader_screen.dart`): highlighted text that follows the voice, transport buttons, speed, sleep timer, text size, fonts and spacing, distraction-free mode.
6. **Settings**: grouped into TTS engine, Playback, Background playback, Storage and downloads, Voice management (with cloning), Reading, Appearance, **AI Providers**, Smart features and Help.
7. Extras: Voice Lab (speed test), Listening stats, Playback log (why did it stop?), Trash, Browser (to pass a site's bot check by hand).

---

## 8. How to run it, change it, and check you did not break it

Everything below is PowerShell from the repo root.

```powershell
flutter pub get          # install packages
flutter analyze          # lint; currently 25 pre-existing notes, no errors
flutter test             # unit and widget tests
flutter run -d windows   # fastest development loop
flutter build apk --release        # Android build (arm64 only, debug-signed)
flutter build windows --release
```

**What "good" looks like right now:** `flutter test` gives about 539 passed, 27 skipped and **10 failed**. The 10 are all in `test/golden_test.dart` because the baseline images were never committed; they are not regressions. Occasionally one `reader_controller_test` case fails only when the whole suite runs, from a Windows "Access denied" file-rename race; it passes alone.

**Windows quirks:** `flutter test` and `flutter build` rewrite `pubspec.lock` and `windows/flutter/generated_plugin*`; restore them with `git checkout -- windows pubspec.lock` before committing unless you meant to change dependencies. Do not run two flutter commands at the same time.

**Rules worth tattooing on your hand** (full list in `AGENTS.md`):
- Changing how text becomes sentences or speech? Bump `Library.audioFormat`.
- Keep `Book` JSON backward compatible; give new fields defaults.
- Only one `AudioPlayer`.
- Never let AI return story text; keep the offline fallbacks.
- Keep `android/app/src/main/res/raw/keep.xml` or release builds lose their notification icons.
- Do not commit `release/`, `build/`, voice models or API keys.
- Do not upgrade `sherpa_onnx`, `just_audio*` or `flutter_inappwebview` without retesting on both Android and Windows.

**A good first change to learn the flow:** read `lib/text/sentences.dart` and `test/sentences_test.dart`, add an abbreviation, run that test file, then notice that you must bump `audioFormat` and why.

---

## 9. How done is it? (the honest picture)

| Question | Answer |
|---|---|
| Is the planned feature set built? | Almost all of it for personal use: add from web, EPUB, PDF, photos and search; five voice engines; cloning; chapter index; reader redesign; custom fonts; sleep timer; stats; multi-provider AI. |
| Is it checked on a real phone? | Mostly **no**. Most of the later work (cloning, index-first, AI providers, screen-off option) is verified on Windows and by unit tests only and is labelled "awaiting device verification" in the changelog. |
| Is it ready for other people? | **No.** Release builds use the debug signing key, the package name is a placeholder, model and site licensing was not assessed, and there is no CI. |
| What is not built? | Offline "download the whole novel", scanned-PDF OCR, iOS, and any sync or account feature. |
| Biggest unknowns | Screen-off playback on real phones, cloned-voice quality on the phone, live behaviour of every AI provider, and web-novel index discovery on real sites. |

`interview.md` section 12 turns this into numbers and the questions you will be asked about it.
