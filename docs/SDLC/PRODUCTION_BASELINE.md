# Production baseline

Audit date: 2026-12-14. Method: read the docs and code, ran the tools below. No application behaviour, version or user data was changed by this audit (only files under `docs/SDLC/` were added; the build step writes to git-ignored `build/`).

## Version and git state
| Item | Finding |
|---|---|
| Version in `pubspec.yaml` (working tree) | **0.5.1+13**. Committed value is 0.5.0+12; the bump is an uncommitted edit |
| Branch | `main` at `3c0fea0` (changelog entry for issue #12). Remote `origin/main` exists |
| Tags | **None**. No rollback tag exists |
| Other branches | `claude/packs-77948e` (customization packs core, committed, not merged) |
| Built artifacts | `release/` holds Audiobook-0.3.2 to 0.5.1 APKs (git-ignored, local only). 0.5.1 matches the uncommitted version bump; whether it matches current source is unknown |
| Changelog | `changelog.md` (lowercase) with an "Unreleased" section; no `CHANGELOG.md` |
| Signing | Release APKs use the debug key (AGENTS.md rule 11) |

## Uncommitted work in the working tree (must be separated before any release)
1. **UI redesign by the owner** (pre-existing at session start): `lib/app.dart`, `lib/ui/theme.dart`, `library_screen.dart`, `settings_screen.dart`, `widgets/app_nav.dart`, `widgets/mini_player.dart`, `services/settings.dart`, `integration_test/ui_smoke_test.dart`, plus `pubspec.yaml`/`pubspec.lock` and generated Windows plugin files.
2. **v0.2 features**: sleep timer, per-book voice and speed, listening statistics, sort by date added. Files: `reader_controller.dart`, `app_services.dart`, `voice_service.dart`, `library.dart`, `reader_screen.dart`, `voice_picker.dart`, `voices_screen.dart`, `speed_sheet.dart`, `filter_sort_sheet.dart`, `listening_stats.dart`, `sleep_sheet.dart`, `stats_screen.dart`, and their tests.
3. **CleanDoc**: `lib/text/clean_doc.dart`, `lib/web/parse_template.dart`, `lib/reader/utterances.dart` (now cleans text), `Library.audioFormat` 4 to 5, tests and `test/fixtures/`.

`library.dart` and `reader_controller.dart` contain edits from both sets 2 and 3, so splitting them needs care. A release built from this tree would include all three.

## Implemented features (main, per PRODUCT.md and code)
Working: sentence-by-sentence on-device TTS with look-ahead and loudness normalisation; resume with per-chapter bookmarks; 8 downloadable voices plus custom Hugging Face voices; web-link import with recipe, AI and heuristic extraction; EPUB and text-PDF import; photo OCR import; Find a book (5 sources); library with search, filters, sort, favourites, rename, covers, trash with 30-day restore; chapter list and navigation; background-play service, share intent, playback log; theme mode setting; Voice Lab benchmark.

## Partial or unverified
- Background and screen-off playback, share intent, ML Kit OCR, camera, battery-exemption flow: implemented, **never verified on a device in the available docs** (HANDOFF.md). Interruption recovery in particular is untested.
- Live site checks (`find_book_smoke_test`, bot-protected sites) were last checked in Nov 2026.
- Whether the 0.5.1 APK matches source.

## Not built
Whole-novel offline download, scanned-PDF OCR, offline Telugu OCR, TXT import, manual bookmarks, skip-by-seconds, font family and spacing, library backup, language-specific voice defaults, audio integrity check, iOS.

## Tests
`flutter test` on this machine (Windows, working tree as above): **257 passed, 12 skipped, 10 failed.**
- The 10 failures: cover-palette goldens in `golden_test.dart` (master images are generated per machine and not committed, the file says so) and the voice tests in `tts_engine_test.dart` that need unpacked voices. All 10 fail identically with every uncommitted change stashed.
- The 12 skips are gated audition tests.
- `integration_test/` (3 files) was **not run** in this audit; two need a Windows desktop session and one hits the live network.
- Test coverage is mostly pure logic with fakes. There is no CI. Tests contain a hard-coded local path (`C:/Users/DELL/dev/test-assets`) and reference `tool/pitch_report.py`, which is not in the repo.

## Static analysis
`flutter analyze`: **17 issues**, none errors. Includes two warnings in `lib/books/epub.dart:309` (unnecessary type check, dead code) and one in `test/voice_install_test.dart`; the rest are info lints. HANDOFF.md claimed "no issues" on 2026-11-19, so some are newer (the working-tree redesign and new code add info lints; I fixed the one my own code introduced).

## Build capability
| Build | Result |
|---|---|
| `flutter build windows --release` | **Succeeded**, `build\windows\x64\runner\Release\audiobook.exe` (125 s) |
| `flutter build apk --release` | **Succeeded**, `build\app\outputs\flutter-apk\app-release.apk`, 70.7 MB (195 s) |
| `flutter doctor` | Android licences not all accepted (warning). It did not block the build. Windows, Visual Studio and network OK |

Both builds came from the mixed working tree, so they are not a clean 0.5.0 build and were not copied to `release/`. The APK was not installed on any device.

## Risks
1. **No rollback point**: no git tags; the tree mixes three sets of work.
2. **CleanDoc upgrade effect**: `audioFormat` 4 to 5 deletes all users' cached audio once. Decide before release.
3. **Signing**: debug key. Changing it forces an uninstall.
4. **Device-only features unverified**, especially background playback, which is described as a recurring problem.
5. **Third-party sources**: lightnovel.to licensing not assessed (AGENTS.md rule 13); voice-model licences not checked.
6. **Dependencies**: 59 packages have newer incompatible versions; `flutter_inappwebview` is pinned to a beta. sherpa_onnx and just_audio upgrades need Android and Windows retests.
7. **Stale docs**: README is the Flutter template; `pubspec.yaml` description is "A new Flutter project."; HANDOFF.md's analyze and test counts are out of date.
8. **Settings screen shows "Version 0.5.0+12" hard-coded**, now wrong for the 0.5.1 bump.

## Recommended first implementation task
Not a feature: **Step 0 in RELEASE_PLAN.md**, separating the three uncommitted sets into branches and tagging `v0.5.0`. Then release the already-written v0.2 features (FR-006, FR-010, FR-020 and date-added sort) as 0.5.1 after device testing. First new feature after that: **FR-013 manual bookmarks**, since FR-001 to FR-005 and FR-009 already exist and only need verification.
