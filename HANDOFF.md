# HANDOFF

> **Stale:** this snapshot is from 2026-11-19 (0.5.0). Releases 0.5.1 to 0.8.0 added cloning, engines, the chapter index, the reader redesign and multi-provider AI. For the current state read `UNDERSTANDING_THE_PROJECT.md` (section 9), `interview.md` (section 12) and `changelog.md`; the open questions below still apply.

Snapshot taken 2026-11-19 on branch `main` (2 commits: initial, then "Add LN Audiobook Flutter app source"; working tree was clean). Read `PRODUCT.md` for features and `AGENTS.md` for architecture and rules.

## Verified in this pass
- `flutter analyze`: **no issues**.
- `flutter test`: **164 passed, 12 skipped, 0 failed** on this Windows PC. The skips are the gated audition tests. The real-voice tests in `tts_engine_test.dart` did run and pass here because voice files exist on this machine; on another machine they skip unless `VOICE_TEST_DIR` is set.
- The benchmark inside that test measured Michael at ~0.66 real-time factor on this PC with 4 threads (first sentence ~3.3 s). Phone numbers are not in the repo.

## Not verified (no device or network access in this pass)
- Any Android run: release build, background/screen-off playback, share intent, ML Kit OCR, camera capture, battery-optimisation flow. The Android build was not re-run.
- Integration/smoke tests (`integration_test/`), live network searches, AI features (need an API key).
- Whether the latest `release/Audiobook-0.5.0.apk` matches current source (it was built Nov 12; source files were last touched Nov 11–12).

## Status by area
| Area | Status |
|---|---|
| Reader/producer, bookmarks, retry, idle release | Complete; heavily tested (`reader_controller_test.dart`, 701 lines) |
| Voices and installs (incl. Telugu, custom HF voices) | Complete; tested on PC |
| Web novel ingest and extraction | Complete; recipe/AI/heuristic tests |
| EPUB / text-PDF import | Complete; tested |
| Photo → audio | Built; text-rebuild logic tested, device/OCR paths untested here |
| Find a book | Built (v0.5.0); live-checked on Windows by the previous developer per `docs/` |
| Offline whole-novel download | Not built |
| Scanned-PDF support | Not built (explicit error) |
| iOS | No project folder |

## Known limitations / bugs
No bug list or issue tracker exists. These come from code and comments:
- **Release signing uses the debug key** (`android/app/build.gradle.kts`, TODO still present). `applicationId` TODO also left in place.
- **arm64 only**: emulator (x86) and 32-bit devices cannot run release builds.
- **Photos OCR**: ML Kit is Latin-only (no Telugu); Claude route costs money and needs a key; Windows has no offline OCR.
- **Background playback depends on the phone vendor.** The code has several workarounds (foreground service that stays up while paused, wake lock, battery-exemption prompt, 20-minute idle release). The playback log (Settings) exists because stops were a recurring problem; whether they are fully solved is **unknown**.
- Web novels now try to read a full chapter index (`lib/web/toc_discoverer.dart`, stored on the book; see audit section 4). **Untested against live sites and on a phone**; real sites vary, so check a few (including a paginated and a Cloudflare one). Books with no findable index still use "next" links, where loops, ad/index pages and paywalls are not detected (listed as a quality gap in the plan doc).
- Sites behind Cloudflare may need the user to pass a check in the in-app browser first.
- `lightnovel.to` search matching is word-based (`matchesQuery`); loose or non-English titles can fall through to the library sources.
- The README is the Flutter default; `pubspec.yaml` description is "A new Flutter project."
- Tests contain hard-coded local paths (`C:/Users/DELL/dev/test-assets`) and refer to a "project memory" for voice audition notes and `tool/pitch_report.py`; neither is in the repo.
- Dependencies: 43 packages have newer incompatible versions. `flutter_inappwebview` is a beta pin.
- No CI config, no linted formatting config beyond `flutter_lints`.

## Decisions worth knowing
- **Pre-generated sentence WAVs on disk** rather than streaming TTS: gives exact resume points and lets the notification/lock screen work with a normal playlist. Cost: disk churn (`pruneAudio` keeps chapters −1..+3 of the current book and deletes other books' audio) and an `audioFormat` version to invalidate caches.
- **On-device TTS in an isolate** (`TtsEngine`); voices are downloaded, not bundled, so the APK is ~64 MB (only the 0.5 MB espeak data ships).
- **AI used sparingly and constrained**: Haiku for block selection (cheap, can't alter text); results cached per host in `site_recipes.json` so later chapters need no AI call. Opus only for photo OCR and web search.
- **Singleton `AppServices`** instead of DI/state packages; fakes injected at `ReaderController` for tests.
- **Find a book order**: read-online (lightnovel.to) first, free EPUB libraries only if no match; the AI web search is manual.
- Two player backends chosen at startup by platform (`main.dart`).

## Open questions / blockers
- Licensing/terms of lightnovel.to and of sites users add are not documented anywhere; decide before any distribution beyond personal use.
- Intended distribution (personal only vs. public) is unknown; it drives signing, app id, permissions and licensing of voice models (licences of the Hugging Face models were not checked).
- No recorded phone model/Android version for testing beyond a mention of ColorOS in code comments.

## Recommended next steps
1. Build and install the current source on an Android phone; run the Android-only paths (screen-off 30+ min playback, share from Chrome, photo OCR with ML Kit and Claude, voice downloads). Compare against `release/Audiobook-0.5.0.apk`.
2. Run `integration_test/*` on Windows to confirm the live-site checks (sites change).
3. Set up a real release keystore (keep the old debug-signed APK in mind: switching keys forces an uninstall) and replace the template `applicationId`/description/README.
4. Build offline "download all chapters" for web novels (design sketched in `docs/photos-and-book-search-plan.md`, item 6–7) including loop/ad-page detection.
5. Decide scanned-PDF handling (reuse the photo OCR pipeline is the obvious route).
6. Commit the missing tooling or remove its references (`tool/pitch_report.py`, hard-coded `test-assets` path); add CI running `flutter analyze` and `flutter test`.
7. Review dependency upgrades one group at a time (sherpa_onnx, just_audio*, inappwebview, syncfusion) with Android and Windows retests.
