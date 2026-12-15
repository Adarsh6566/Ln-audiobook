# AGENTS.md

Guide for developers and AI agents working on this repo. Product scope is in `PRODUCT.md`; status and open work is in `HANDOFF.md`. The old `README.md` is the Flutter template stub, and `docs/photos-and-book-search-plan.md` is the design/status note for photo import and Find a book, and `docs/AUDIT-ai-providers.md` is the audit and design note for the multi-provider AI layer.

## Stack
- Flutter, Dart SDK `^3.13.4`, Material, `flutter_lints` (`analysis_options.yaml` excludes `build/`, `android/`, `windows/`).
- TTS: `sherpa_onnx` (Piper / Supertonic / Kokoro / Kitten models) run in a background isolate.
- Playback: `just_audio` + `just_audio_background` (Android foreground service) + `audio_session`; on Windows `just_audio_media_kit` / `media_kit_libs_windows_audio`.
- Content: `html`, `xml`, `archive` (EPUB/zip), `syncfusion_flutter_pdf` (PDF), `google_mlkit_text_recognition` (OCR), `image_picker`, `file_picker`, `flutter_inappwebview` **pinned to 6.2.0-beta.3**, `http`, `flutter_secure_storage` (AI provider keys).
- Android: Kotlin, AGP 9.1.0, Kotlin 2.4.0, Java 17, `android.newDsl=false`, `android.builtInKotlin=false`. Windows: stock Flutter runner.
- No state-management package: `ChangeNotifier` + a global singleton.

## Commands (PowerShell, repo root)
```powershell
flutter pub get
flutter analyze                      # 25 pre-existing infos/warnings, none in lib/ai or the AI screens
flutter test                         # ~539 passed, 27 skipped; the 10 golden_test.dart tests fail (no baselines committed)
flutter run -d windows               # fastest dev loop
flutter run -d <android-device>
flutter build apk --release          # arm64 only; debug-signed
flutter test integration_test/ui_smoke_test.dart -d windows
flutter test integration_test/find_book_smoke_test.dart -d windows   # hits the real network
flutter test integration_test/windows_smoke_test.dart -d windows     # optional NOVEL_PDF env var
```
Android builds need `android/local.properties` (`flutter.sdk`, `sdk.dir`); it is machine-local. Windows needs Visual Studio C++ tooling (standard Flutter requirement; not verified in this pass beyond the tests above).

Gated tests: `AUDITION=1` enables `voice_audition_test.dart` and `exclamation_audition_test.dart`; `tts_engine_test.dart` needs unpacked voices in `VOICE_TEST_DIR` (default `C:/Users/DELL/dev/test-assets`) and is skipped otherwise. `voice_audition_test.dart` mentions `tool/pitch_report.py`, which is **not in the repo**.

## Architecture
`lib/main.dart` initialises audio per platform, calls `AppServices.init()`, runs `AudiobookApp` (`lib/app.dart`). `AppServices` (`lib/services/app_services.dart`) is the composition root and global (`AppServices.instance`): `Settings`, `VoiceService`, `Library`, `RecipeStore`, `PageFetcher`, the single `AudioPlayer`, `ReaderController`, `PlaybackLog`, `AiService`. Screens read it directly; keep logic out of it.

Reading pipeline:
`Library`/`Book` → `ChapterSource.load` (disk cache, else download + extract for web books) → `LoadedChapter.build` (`reader/utterances.dart`: paragraphs → sentences → speech units with pauses, via `text/`) → `ReaderController._produce` synthesises each utterance with `TtsEngine`, normalises loudness, writes a WAV (`library/audio/<book>/ch_N/s_00000.wav`), appends it to the player playlist → player index events update the saved position.

### Folder map
| Path | Responsibility |
|---|---|
| `lib/reader/reader_controller.dart` | The core: producer loop, look-ahead, retry/backoff, idle release, position tracking, status. Most behaviour lives here. |
| `lib/reader/audio_out.dart` | `AudioOut` interface + `JustAudioOut`. Tests use a fake. |
| `lib/reader/chapter_source.dart` | `WebChapterSource`: cache → fetch → browser fallback → extract; follows "next" links; handles `#part-N` fragments. |
| `lib/reader/utterances.dart` | Utterance/pause model. Changing it invalidates cached audio (see below). |
| `lib/reader/font_validation.dart`, `custom_fonts.dart` | Imported reader fonts: byte validation, private storage, `FontLoader` registration. Settings holds only `readerFont = 'custom:<id>'`. Display only; never touches utterances or `audioFormat`. |
| `lib/ui/reader_typography.dart`, `widgets/chapter_view.dart`, `follow_policy.dart` | Reader text look as one value; the scrolling chapter text with highlight-follow; when auto-scroll should move. See `docs/reader-typography-audit.md`. |
| `lib/library/library.dart` | `Book`, `ChapterRef`, `BookKind {web, epub, pdf, photos}`, `Library` (JSON shelf, chapter cache, audio files, `audioFormat`). |
| `lib/tts/` | `clone_profiles.dart` + `clone_guard.dart` (cloned voices from the user's recording, see `docs/voice-cloning.md`), `engines.dart` (engine grouping, Pocket group), `voice_catalog.dart` (voices), `voice_pack.dart` (download/install, Piper conversion), `tts_engine.dart` (isolate worker), `custom_voice.dart` (HF link voices). |
| `lib/text/` | `sentences.dart` (splitting, speech units), `numbers.dart`, `telugu.dart`. |
| `lib/audio/` | `wav.dart`, `loudness.dart`, `voice_sample.dart` (cloning clip decode/validate/prepare). |
| `lib/ai/` | Provider-independent AI. `ai_types.dart` (capabilities, `AiFeature`, `AiModel`, `AiRequest/Response`, typed `AiError`s, `redactSecrets`, `maskKey`), `ai_provider.dart` (`AiProvider` adapter interface + `AiTransport` HTTP/retry/SSE), `providers/*.dart` (one adapter each: Anthropic, OpenAI, Gemini, DeepSeek, OpenRouter, Groq, Mistral; `chat_completions.dart` is shared plumbing only), `registry.dart` (the list of adapters), `ai_config.dart` (active provider, per-provider model, per-feature overrides; saved in settings.json), `key_store.dart` (secure-storage keys, masks, delete-all), `ai_service.dart` (`AiService`: resolves feature → provider/model, checks capabilities, calls the adapter). |
| `lib/web/` | `toc_discoverer` (chapter index of a web novel; merged by `Library.applyToc`), `page_fetcher`, `browser_fetcher` (headless WebView), `page_blocks` → `heuristic` / `ai_finder` / `site_recipes` → `chapter_extractor`; `chapter_splitter`. |
| `lib/books/` | `epub`, `pdf_book`, `importer` (isolate), `page_reader` (ML Kit / Claude OCR), `ocr_text`, `photo_book`. |
| `lib/search/` | `book_search` (sources, `findBook`), `book_download`, `ai_web_search`. |
| `lib/services/` | settings, voice service, playback log, share intents, background-play helpers. |
| `lib/ui/book_index_screen.dart` | The first screen of every book kind (web, EPUB, PDF, photos): chapter index + Resume; reads a web novel's chapter list with loading/error/no-index states. Opening a book or chapter never plays (`autoplay: false`); only the reader's play does. See `docs/index-first-audit.md`. |
| `lib/ui/ai_providers_screen.dart` | Settings → AI Providers: per-provider key/test/model, active provider, per-feature overrides, delete all keys. |
| `lib/ui/` | One file per screen; `theme.dart`. |
| `lib/bench/` | Voice benchmark used by Voice Lab. |
| `android/app/src/main/kotlin/.../MainActivity.kt` | MethodChannels `audiobook/share` and `audiobook/system`. |
| `android/app/src/main/res/raw/keep.xml`, `proguard-rules.pro` | Release-build shrinker protections (see rules). |
| `assets/espeak-ng-data-en.zip` | English pronunciation data, unpacked on first voice install. |
| `test/`, `integration_test/` | Unit tests (mostly pure logic with fakes) and desktop smoke tests. |

### Data on disk (app support dir)
`settings.json` (includes the non-secret `ai` object: active provider, models, per-feature overrides; never a key), `site_recipes.json`, `playback_log.txt`, `voices/`, `voice_clones/<id>/` (cloned-voice samples), `library/library.json` (written atomically via `.tmp`), `library/books/<id>/chapter_N.json`, `library/audio/` (+ `format` marker). AI provider keys are in secure storage only: Claude under `anthropic_api_key` (unchanged, so old installs need no migration), the others under `ai_key_<provider id>`. Android: Keystore-backed; Windows: the plugin's per-user DPAPI-encrypted store.

## Conventions observed
- Doc-comment at the top of each file (`library;`) explaining the file's purpose; comments explain *why*, often citing a past bug. Match that.
- Pure logic is kept free of Flutter/IO so it can be unit-tested; I/O sits behind small interfaces (`AudioOut`, `ChapterSource`, `SpeechSynth`, `BookSource`, `PageReader`).
- Files are written to `.tmp` then renamed. Errors are classes with a user-readable `toString()` shown directly in the UI.
- UI strings are plain English written for the end user; no localisation framework.
- `Platform.isAndroid` branches separate phone vs Windows behaviour. Keep Windows working.

## Rules and precautions
0. **Index first, no surprise audio.** Every book opens on `BookIndexScreen`; code that enters the reader from a tap must use `autoplay: false` (`open`/`listenTo`). Only an explicit play (reader transport, lock screen) starts narration, and an already-playing chapter is left alone.
1. **Bump `Library.audioFormat`** whenever text→utterance splitting, number/abbreviation expansion, loudness or pauses change; otherwise stale cached WAVs misalign with sentences. Old audio is deleted on mismatch.
2. **`Book.fromJson`/`toJson` must stay backward compatible** with shelves from older versions (`test/library_compat_test.dart` guards 0.4.0). New `BookKind` values or fields need defaults.
3. **One `AudioPlayer` only** (just_audio_background limitation). Don't create a second.
4. **Keep `keep.xml`** (`@drawable/audio_service_*`). Without it release builds strip notification icons and background playback dies after minutes. Keep the ML Kit `-dontwarn` rules in `proguard-rules.pro`.
5. **Don't capture large closures in `Isolate.run`**: build the closure in a top-level function (see `importer.dart`; an earlier voice-install crash came from this).
6. **The AI never returns story text** for chapter finding: `AiChapterFinder` returns block numbers/links only. Preserve that property. (Photo OCR does transcribe the page by design.)
7. **Don't leave the AI-driven paths without an offline fallback** (heuristic extractor, ML Kit OCR).
7a. **AI features call `AiService`, never a vendor.** Provider-specific code (URLs, headers, body shapes, error codes) lives only in `lib/ai/providers/`. Features declare what they need as `AiFeature.needs`; don't fake a capability a provider lacks. A new provider is one adapter + one line in `registry.dart`, plus tests with a fake HTTP client.
7b. **Keys only in secure storage.** Never in `settings.json`, logs, `playback_log.txt` or error text; show `maskKey` only. Error details from providers go through `redactSecrets`. Tests must use fake keys and no network.
8. **Android ABI filter**: only arm64 is packaged (`packaging.jniLibs.excludes`). x86 emulators and 32-bit phones won't run release APKs.
9. **`flutter_inappwebview` is pinned to a beta**; test both Android and Windows before upgrading it or `sherpa_onnx`/`just_audio*`.
10. Don't commit `release/`, `build/`, voice models, or API keys. `release/` is git-ignored and holds ~400 MB of APKs.
11. Release builds are signed with the **debug key**; changing signing will break in-place updates for existing installs.
12. Run `flutter analyze` and `flutter test` before finishing; for UI or playback changes also run the Windows smoke tests. Phone-only behaviour (background play, share intent, ML Kit) cannot be tested on Windows.
13. Third-party sites: library sources send a descriptive user agent (`searchUserAgent`; Wikimedia asks for one). The plan doc intended free/legal sources only, but the shipped first source, lightnovel.to, is a web-novel index whose licensing status was not assessed; see HANDOFF.md.
