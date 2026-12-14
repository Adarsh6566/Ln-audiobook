# Release plan

Versions come from `pubspec.yaml` (semantic versioning, build number increments every release). One task = one complete, independently testable feature. A release may group several finished tasks, but only after all of them pass regression together.

## State today
- Last committed baseline: `main` at `3c0fea0`. `pubspec.yaml` in the working tree says **0.5.1+13** (uncommitted change from 0.5.0+12). `release/Audiobook-0.5.1.apk` exists locally (git-ignored).
- No git tags. No `CHANGELOG.md`: the file is `changelog.md` with an "Unreleased" section.
- The working tree mixes three unrelated sets of uncommitted work (see PRODUCTION_BASELINE.md). They must be separated and committed before anything is released.

## Step 0: clean the baseline (before any feature)
1. Decide what to do with each uncommitted set: UI redesign (owner), v0.2 features (sleep timer, per-book prefs, stats, date-added sort), CleanDoc.
2. Commit each set on its own branch with its tests; do not release them together.
3. Tag the last known-good commit `v0.5.0` for rollback.

## Proposed releases
The roadmap in the planning note is kept, corrected for what already exists.

| Release | Contents | Notes |
|---|---|---|
| 0.5.1 | Date-added sort, sleep timer (FR-006), per-book voice and speed (FR-010), statistics (FR-020) | Already written; needs review, device testing, and splitting into separate commits. Candidate first release |
| 0.5.2 | CleanDoc (watermark and hidden-text cleanup) | Separate because it clears all cached audio once (`audioFormat` 4 to 5) |
| 0.6.0 | FR-013 manual bookmarks, FR-012 skip by time | Playback experience |
| 0.7.0 | FR-011 TXT import, FR-014 duplicates, FR-016 metadata | Content management |
| 0.8.0 | FR-008 storage, FR-024 cache integrity | Offline management |
| 0.9.0 | FR-017/018 whole-novel download | Needs design first |
| 0.10.0 | FR-021 backup, FR-022 history | |
| 0.11.0 | FR-019 scanned PDF, FR-023 language defaults | |
| later | FR-007 interruption recovery fixes | Needs a phone first |

FR-001 to FR-005 and FR-009 are already shipped: they need verification tasks (a short test pass on a device), not releases.

## Release procedure
1. Branch from the tagged baseline; implement one task; tests written first or with it.
2. `flutter analyze` (no new issues) and `flutter test` (no new failures against the known baseline below).
3. For UI or playback: `flutter test integration_test/ui_smoke_test.dart -d windows`.
4. Review the full diff for unrelated changes.
5. Merge, bump `version:` and build number, update `changelog.md`.
6. `flutter build apk --release` and `flutter build windows --release`; keep the previous APK in `release/`.
7. Tag `vX.Y.Z`. Do not publish or distribute without the owner's say-so.
8. Install the actual APK on a phone and run the checks marked "device" in the task.

## Known test baseline (2026-12-14, includes uncommitted work)
`flutter test`: 257 passed, 12 skipped, 10 failed. All 10 failures are in `golden_test.dart` (master images are not committed by design) and `tts_engine_test.dart` (needs unpacked voices). Each of these failed identically with all uncommitted work stashed. A release must not add to this list.
