# Product: LN Audiobook ("Audiobook")

A personal Flutter app that reads books aloud with an **on-device** neural voice. The app's UI name is "Audiobook" (Android package `com.personal.audiobook`); the first commit calls it "LN Audiobook". Current version: **0.8.0+19** (this file was written at 0.5.0; see `UNDERSTANDING_THE_PROJECT.md` and `interview.md` for the current picture) (`pubspec.yaml`). It is a personal, side-loaded project: nothing in the repo shows a store release, accounts, or a backend.

Status labels used below: **Working** (code present and covered by a passing test or a documented live check), **Partial**, **Not built**, **Unverified**.

## Purpose
Turn web novels, ebooks, PDFs and photographed pages into listening material without cloud TTS. Speech is generated locally, sentence by sentence, a few minutes ahead of the listener. The app also targets listening with the screen off.

## Target users
The single owner (the code and docs refer to "your phone", "ColorOS", Telugu content). English and Telugu listeners. Nothing indicates a wider audience, multi-user support, or a public release. Intended audience beyond the owner: **unknown**.

## Platforms
| Platform | State |
|---|---|
| Android (arm64 only) | Primary target. APKs 0.3.2–0.5.0 were built locally (in git-ignored `release/`). Debug-signed. |
| Windows desktop | Working as a secondary/dev target (smoke-tested; a built copy sits in `release/windows/`). No background service, no share intent, no battery card, no camera, no ML Kit OCR. |
| iOS / macOS / Linux / web | Not scaffolded (no `ios/`, `macos/`, `linux/`, `web/` folders). Some code mentions `Platform.isIOS` but it is unusable. |

## Core features
| Feature | State | Where |
|---|---|---|
| Sentence-by-sentence reading with look-ahead (8 min), pauses between sentences/paragraphs/scene breaks, loudness normalisation | Working | `lib/reader/`, `lib/audio/` |
| Resume: per-book position plus a bookmark in every chapter left part-way | Working | `lib/library/library.dart` |
| Voices: Alan, Norman (Piper, en), Sam, Ava (Supertonic), Michael (Kokoro), three Telugu Piper voices; each downloaded on demand from Hugging Face | Working (engine tests run real models on PC). Real-phone speed per voice: **unknown** from the repo; the catalog text claims Michael is "slow to start on most phones". | `lib/tts/` |
| Voice cloning: make a narrator from your own WAV recording (Pocket TTS, on device, English only) | Built; Windows-verified, **awaiting phone verification** (`docs/voice-cloning.md`) | `lib/tts/clone_*.dart`, `ui/voice_cloning_screen.dart` |
| Custom voice by pasting a Hugging Face repo link (any sherpa-onnx model) | Working (code + `voice_install_test`); untested against arbitrary repos | `lib/tts/custom_voice.dart` |
| Add web link: fetch a chapter page, extract the story text, follow "next" links as you listen, cache chapters | Working | `lib/web/`, `lib/ui/add_link_screen.dart` |
| Text extraction ladder: saved per-site recipe → Claude Haiku picks blocks (needs API key) → offline heuristic | Working | `lib/web/chapter_extractor.dart` |
| Bot-protected sites: fall back to a headless WebView, plus a visible in-app browser to pass checks manually | Working on Android/Windows per code; **unverified** on current sites | `lib/web/browser_fetcher.dart`, `lib/ui/browser_screen.dart` |
| One page that holds many chapters is split (contents list or "Chapter N"/Telugu headings) | Working | `lib/web/chapter_splitter.dart` |
| Import EPUB (2 and 3 TOC) | Working | `lib/books/epub.dart` |
| Import PDF (rebuilds paragraphs, strips headers/footers, chapters from bookmarks / printed TOC / headings / page ranges) | Working for text PDFs. **Scanned PDFs are rejected** ("not supported yet"). | `lib/books/pdf_book.dart` |
| Photos of pages → text → audio. OCR engines: ML Kit (offline, Latin only, Android) or Claude Opus (any language incl. Telugu, needs key, ~2–3 US cents/page per the plan doc) | Working in code + unit tests of the text rebuild; **not checked on a real phone this session or by the docs' own admission** | `lib/books/page_reader.dart`, `ocr_text.dart`, `lib/ui/photo_import_screen.dart` |
| Find a book by name: lightnovel.to first (read online); if absent, Standard Ebooks, Project Gutenberg, Wikisource (en, plus Telugu) EPUB downloads; optional AI web search fallback | Working. Live-checked on Windows in Nov 2026 per `docs/photos-and-book-search-plan.md`. | `lib/search/`, `lib/ui/find_book_screen.dart` |
| Chrome → Share → Audiobook opens Add web link | Working on Android (code); **unverified** here | `MainActivity.kt`, `services/share_intents.dart` |
| Background/screen-off playback (foreground media service, notification controls, audio focus, battery-optimisation card) | Implemented; effectiveness is phone-dependent and **not verifiable from the repo** | `main.dart`, `services/background_play.dart`, `ui/background_play_card.dart` |
| Playback log (diagnoses "why did it stop") | Working | `services/playback_log.dart` |
| Voice Lab (speed benchmark) | Working | `ui/audio_lab_screen.dart`, `bench/` |
| Settings: voice, threads, speed, continue-to-next, text size, API key (secure storage), clear audio, forget site patterns | Working | `ui/settings_screen.dart` |

## User workflows
1. **First run:** empty shelf → pick a voice and download it (61–150 MB) → add content.
2. **Add content** (Add button): *Find a book*, *Add web link*, *Import PDF or EPUB*, *Photos of pages*.
3. **Web novel:** link → "Find the story" → preview (method, word count, next-link found?) → *Listen*. Later chapters are fetched as you listen.
4. **Multi-chapter page / PDF / EPUB:** goes to a chapter list (`BookIndexScreen`), tap a chapter to listen.
5. **Photos:** take/choose photos, reorder, choose OCR engine, review/edit text, save as new book or append to an existing photo book.
6. **Listening:** reader screen with sentence-highlighted text, prev/next sentence and chapter, speed, text size, tap a paragraph to jump.

## Network use and cost
- Anthropic API is optional and user-supplied: Haiku (`claude-haiku-4-5`) for chapter finding, `claude-opus-5-5` for photo OCR and AI web search. Key stored with `flutter_secure_storage`.
- Other hosts: Hugging Face (voices), lightnovel.to, gutenberg.org, standardebooks.org, wikisource.org, and whatever novel sites the user adds.

## Not built / known gaps
- Saving a whole web novel for offline listening (plan doc explicitly lists it as not built).
- Scanned-PDF OCR; offline Telugu OCR; page auto-crop/deskew; two-page spread splitting; Windows offline OCR (all listed as ideas in the plan doc).
- Sync, accounts, export, sleep timer: none found in code. (Speed is a global setting; the reader's speed picker calls `player.setSpeed` directly, and whether it also saves to settings was not checked.)
- Sources without adapters: justlightnovel.com (parked domain), empirenovel.com (Cloudflare check) — per the plan doc.
- Release signing: release builds use the debug keystore.
