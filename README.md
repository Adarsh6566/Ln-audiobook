<div align="center">

# 🎧 <span style="color:#7C3AED; font-family:'Segoe UI',Arial,sans-serif;">LN Audiobook</span> <span style="color:#F59E0B;">— Audiobook</span>

<p style="color:#6B7280; font-size:16px; font-family:'Segoe UI',Arial,sans-serif;">
Turn <b style="color:#7C3AED;">web novels</b>, <b style="color:#059669;">EPUBs</b>, <b style="color:#DC2626;">PDFs</b> and <b style="color:#2563EB;">photos of pages</b> into listening material — <b>100% on-device neural voice</b>. No cloud TTS. Screen-off friendly.
</p>

![version](https://img.shields.io/badge/version-0.8.0+19-7C3AED?style=for-the-badge)
![flutter](https://img.shields.io/badge/Flutter-3.13-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![android](https://img.shields.io/badge/Android-arm64-3DDC84?style=for-the-badge&logo=android&logoColor=white)
![windows](https://img.shields.io/badge/Windows-dev_loop-0078D4?style=for-the-badge&logo=windows&logoColor=white)
![tts](https://img.shields.io/badge/TTS-on_device sherpa__onnx-F59E0B?style=for-the-badge)
![tests](https://img.shields.io/badge/tests-539_passed-059669?style=for-the-badge)

**👆 Personal, side-loaded project. No accounts. No backend. No store release (yet).**

**New here? Start with [`UNDERSTANDING_THE_PROJECT.md`](UNDERSTANDING_THE_PROJECT.md), then [`interview.md`](interview.md).**

[✨ Features](#-features) • [🚀 Quick start](#-quick-start) • [📖 How it works](#-how-it-works) • [🗺️ Roadmap to 1.0](#️-roadmap-to-10) • [⚠️ Know before you share](#️-know-before-you-share)

</div>

---

## <span style="color:#7C3AED;">✨ Features</span>

### <span style="color:#2563EB;">📚 Add anything</span>

| Way in | What happens | Status |
|---|---|---|
| 🔍 **Find a book** | Type a title → <font color="#7C3AED"><b>lightnovel.to</b></font> first for read-online, else <font color="#059669"><b>Standard Ebooks / Gutenberg / Wikisource (incl. Telugu)</b></font> EPUB download. Optional AI web-search fallback (any provider that can search the web). | ✅ Working |
| 🔗 **Add web link** | Paste a chapter URL → story text extracted, <b>next-chapter</b> followed as you listen, chapters cached. | ✅ Working |
| 📄 **Import EPUB / PDF** | EPUB 2/3 TOC. Text-PDFs rebuilt (headers/footers stripped, chapters from bookmarks / TOC / headings). | ✅ Working / <font color="#DC2626">scanned PDFs rejected — not built</font> |
| 📸 **Photos of pages** | Camera/gallery → reorder → OCR → edit → save as book or append over sittings. ML Kit offline (Latin only, Android) or an AI provider that reads images (any language incl. Telugu; cost depends on the provider and model). | ✅ Code-complete, <font color="#F59E0B">phone-untested</font> |

### <span style="color:#059669;">🎙️ Listen your way</span>

- 🗣️ **Sentence-by-sentence speech** with 8-min look-ahead, pauses for sentences / paragraphs / scene breaks, loudness normalisation.
- 💜 Voices: **Alan, Norman** (Piper en) • **Sam, Ava** (Supertonic) • **Michael** (Kokoro) • 3× Telugu Piper — all downloaded on demand (61–150 MB) from Hugging Face. Plus **custom voice via HF link**.
- 🔖 **Resume everywhere** — per-book position + a bookmark in every half-finished chapter. Sentence-highlighted reader, tap-paragraph-to-jump, speed + text-size controls.
- 🌙 **Screen-off / background playback** — foreground media service, notification controls, audio-focus handling, battery-exemption card, playback log (`Settings → Playback log`) to answer *“why did it stop?”*
- 🧪 **Voice Lab** — per-voice speed benchmark.
- 📤 **Chrome → Share → Audiobook** opens Add-link directly (Android).

> <font color="#6B7280">Generated audio is cached as per-sentence WAVs (<code>library/audio/&lt;book&gt;/ch_N/s_00000.wav</code>) so resume is exact and lock-screen controls just work. Old chapters auto-pruned. Changing splitting/pauses bumps <code>Library.audioFormat</code> to invalidate stale audio.</font>

---

## <span style="color:#F59E0B;">🚀 Quick start</span>

```powershell
# 1. Get packages
flutter pub get

# 2. Check + test (do this before every PR)
flutter analyze
flutter test

# 3. Run — Windows is the fastest dev loop
flutter run -d windows
flutter run -d <android-device>

# 4. Release APK (arm64 only, debug-signed for now)
flutter build apk --release
```

| Requirement | Note |
|---|---|
| Flutter / Dart `^3.13.4` | Material, `flutter_lints` |
| Android | `android/local.properties` with `flutter.sdk` + `sdk.dir` (machine-local, not committed). Kotlin 2.4.0 / AGP 9.1.0 / Java 17 |
| Windows | Visual Studio C++ tooling (standard Flutter requirement) |
| First run | Pick a voice → download it → Add content → Listen |

**Smokes:**

```powershell
flutter test integration_test/ui_smoke_test.dart -d windows
flutter test integration_test/find_book_smoke_test.dart -d windows   # hits real network
flutter test integration_test/windows_smoke_test.dart -d windows     # optional $env:NOVEL_PDF
```

> <font color="#6B7280">Gated tests: <code>AUDITION=1</code> enables voice audition tests. <code>tts_engine_test.dart</code> needs unpacked voices in <code>VOICE_TEST_DIR</code> (else skipped).</font>

---

## 🤖 AI providers (optional)

Everything works without AI. A provider adds smarter chapter finding on new
sites, photo page reading in any language (including Telugu) and web search for
books. **Settings → AI Providers** supports Anthropic Claude, OpenAI, Google
Gemini, DeepSeek, OpenRouter, Groq and Mistral. You bring your own key; there
is no LN Audiobook account or server.

1. Open Settings → AI Providers, tap a provider, paste its key (eye icon to
   show/hide) and **Save key**. The app checks it immediately; **Test
   connection** repeats the check without spending tokens.
2. Several providers can hold a key at once. Mark one **active**; it serves
   every feature unless a feature has its own override (Features list).
3. Pick a model per provider, or leave it on **Automatic** (the app chooses a
   suitable model per feature: Claude uses Haiku for chapter finding and Opus for
   photo reading and search, as before). The list is fetched live from the
   provider; a built-in list is used if that fails, and any model ID can be typed.
4. A feature will only accept a model that has what it needs (photo reading
   needs vision, web search needs a search tool). DeepSeek has no vision or
   search, Mistral and Groq have no search here, only Groq's Llama 4 models read
   images, and so on; unsupported choices are greyed out with the reason.

| Provider | Key from | Chapter finding | Photo reading | Web search |
|---|---|---|---|---|
| Claude | console.anthropic.com | yes | yes | yes |
| OpenAI | platform.openai.com | yes | yes | yes (Responses API) |
| Gemini | aistudio.google.com | yes | yes | yes (Google Search) |
| DeepSeek | platform.deepseek.com | yes (JSON mode) | no | no |
| OpenRouter | openrouter.ai | model-dependent | model-dependent | yes (web plugin) |
| Groq | console.groq.com | yes | Llama 4 models | no |
| Mistral | console.mistral.ai | yes | vision models | no |

**Privacy.** Using a provider sends what a feature needs straight from your
device to that provider with your key: the page text and links for chapter
finding, the photo for page reading, your search words for web search. That
provider's privacy terms and billing apply. Keys are stored only in secure
storage (Android Keystore; on Windows the per-user DPAPI-encrypted store), are
masked after saving (last four characters), are never written to
`settings.json` or logs, and are scrubbed from error text. **Delete all keys**
is at the bottom of the screen. Existing Claude users keep their saved key and
nothing needs re-entering.

Adding a provider: write one adapter in `lib/ai/providers/` and list it in
`lib/ai/registry.dart` (see `docs/AUDIT-ai-providers.md` for the design).

---

## <span style="color:#2563EB;">📖 How it works</span>

```
Library / Book
  → ChapterSource.load   (disk cache → fetch → browser fallback → extract)
  → LoadedChapter.build  (paragraphs → sentences → speech units + pauses)
  → ReaderController._produce  (sherpa_onnx isolate → loudness norm → WAV → playlist)
  → just_audio playlist  (index events → saved position)
```

**Extraction ladder** — `lib/web/chapter_extractor.dart`:
`saved per-site recipe` → `AI provider picks blocks (optional key, returns block numbers only — never story text)` → `offline heuristic`

**Composition root:** `AppServices` (`lib/services/app_services.dart`) — `Settings`, `VoiceService`, `Library`, `RecipeStore`, `PageFetcher`, single `AudioPlayer`, `ReaderController`, `PlaybackLog`. Screens read it directly. No Riverpod/Bloc — just `ChangeNotifier`.

**On disk (app support dir):** `settings.json` • `site_recipes.json` • `playback_log.txt` • `voices/` • `library/library.json` (atomic via `.tmp`) • `library/books/<id>/chapter_N.json` • `library/audio/` (+ `format` marker). AI provider keys live in **secure storage**, never `settings.json` (which holds only the non-secret choice of provider/model).

<details>
<summary><b>📁 Folder map</b></summary>

| Path | Does what |
|---|---|
| `lib/reader/` | `reader_controller.dart` (producer loop, look-ahead, retry/backoff, idle release) • `utterances.dart` • `chapter_source.dart` • `audio_out.dart` |
| `lib/tts/` | `voice_catalog.dart` • `voice_pack.dart` • `tts_engine.dart` (isolate) • `custom_voice.dart` |
| `lib/text/` | `sentences.dart` • `numbers.dart` • `telugu.dart` |
| `lib/audio/` | `wav.dart` • `loudness.dart` |
| `lib/web/` | `page_fetcher` • `browser_fetcher` (headless WebView) • `page_blocks` → `heuristic` / `ai_finder` / `site_recipes` → `chapter_extractor` • `chapter_splitter` |
| `lib/books/` | `epub` • `pdf_book` • `importer` (isolate) • `page_reader` (ML Kit / AI OCR) • `ocr_text` • `photo_book` |
| `lib/search/` | `book_search` • `book_download` • `ai_web_search` |
| `lib/services/` | settings, voice service, playback log, share intents, background-play |
| `lib/ui/` | one file per screen + `theme.dart` |
| `lib/bench/` | voice benchmark for Voice Lab |
| `android/…/MainActivity.kt` | `audiobook/share` + `audiobook/system` channels |

</details>

---

## <span style="color:#059669;">🧰 Tech</span>

![Flutter](https://img.shields.io/badge/Flutter-02569B?style=flat&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-0175C2?style=flat&logo=dart&logoColor=white)
![sherpa-onnx](https://img.shields.io/badge/sherpa__onnx-TTS-7C3AED?style=flat)
![just_audio](https://img.shields.io/badge/just__audio-playback-059669?style=flat)
![ML Kit](https://img.shields.io/badge/ML_Kit-OCR-F59E0B?style=flat&logo=google&logoColor=white)
![AI providers](https://img.shields.io/badge/AI-7_providers_(optional)-D97757?style=flat)
![Kotlin](https://img.shields.io/badge/Kotlin-7F52FF?style=flat&logo=kotlin&logoColor=white)

TTS on-device (`sherpa_onnx`: Piper / Supertonic / Kokoro / Kitten) • Playback `just_audio` + `just_audio_background` + `audio_session` (Windows: `just_audio_media_kit`) • Content `html` `xml` `archive` `syncfusion_flutter_pdf` `google_mlkit_text_recognition` `image_picker` `file_picker` `flutter_inappwebview@6.2.0-beta.3` `http` `flutter_secure_storage`

---

## <span style="color:#7C3AED;">🗺️ Roadmap to 1.0</span>

> <font color="#6B7280">Audit in progress — this list will grow. Big-ticket items already known:</font>

- [ ] 🔑 Real release signing + proper `applicationId` (today: **debug key** — switching later forces uninstall)
- [ ] 📱 Android proof pass: 30+ min screen-off playback, share intent, ML Kit + Claude OCR, voice downloads, vendor battery quirks
- [ ] 💾 Offline **“download whole novel”** job (polite crawl: 1 req at a time, 1–2 s gap, loop/ad/paywall detection, resume + progress)
- [ ] 🛡️ Next-link hardening: loop / ad-page / paywall / Cloudflare detection
- [ ] 📷 Scanned-PDF via photo-OCR pipeline • Telugu offline OCR decision • auto-crop/deskew • two-page split • Windows offline OCR
- [ ] 🧹 Release hygiene: real description + screenshots, store metadata, `release/` stays git-ignored, no models/keys committed, CI (`analyze` + `test`), dependency upgrades in groups (`sherpa_onnx`, `just_audio*`, `inappwebview`, `syncfusion`)
- [ ] 🗑️ Remove or restore dangling refs: `tool/pitch_report.py`, hard-coded `C:/Users/DELL/dev/test-assets`

See [`PRODUCT.md`](PRODUCT.md) (scope) • [`HANDOFF.md`](HANDOFF.md) (status) • [`AGENTS.md`](AGENTS.md) (architecture + rules for contributors/agents) • [`docs/photos-and-book-search-plan.md`](docs/photos-and-book-search-plan.md) (photo + find-a-book design notes).

---

## <span style="color:#DC2626;">⚠️ Know before you share</span>

- 🔍 **Sources:** free-library search (Gutenberg, Standard Ebooks, Wikisource) is safe. The shipped extra source **`lightnovel.to`** is a web-novel index whose **licensing was never assessed** — decide before any distribution beyond personal use.
- 🎤 **Voice licences** for the Hugging Face models were not checked.
- 📦 **arm64 only** — x86 emulators / 32-bit phones can't run release APKs.
- 🔋 **Background playback is vendor-dependent** (ColorOS etc.) — workarounds + idle-release + playback log exist, but long screen-off stability is still *unknown*.

---

<div align="center">
<p style="color:#7C3AED; font-family:'Segoe UI',Arial,sans-serif;"><b>Made for one listener. Built to read everything.</b> 🎧📖</p>
<p style="color:#9CA3AF; font-size:12px;">Personal project — v0.5.0+12 · <a href="PRODUCT.md">Product</a> · <a href="HANDOFF.md">Handoff</a> · <a href="AGENTS.md">For contributors & agents</a></p>
</div>
