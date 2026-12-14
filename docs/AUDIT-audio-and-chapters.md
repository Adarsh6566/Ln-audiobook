# Audit: background playback, TTS engines, settings, web chapter index

Checked against the code on 2026-12-14 (main at 0.5.2+14). Companion to AGENTS.md.

## 1. Screen-off playback: DONE in this pass (device check pending)
Existed: `BackgroundPlayCard` (shelf + Settings) asking for battery-optimisation exemption; `BackgroundPlay`
channel (`isIgnoringBatteryOptimizations`, `requestIgnoreBatteryOptimizations`); foreground service via
`just_audio_background`; `configureAudioFocus`.
Gaps found: no way to dismiss the card, no stated reason beyond one sentence, no way to turn screen-off play off.
Changed: card has a "Not now" X (stored as `Settings.backgroundPromptDismissed`, never reshown on the shelf, still
shown in Settings); clearer wording; new `Settings.backgroundPlayback` (default true = unchanged behaviour). When off,
`app.dart` onHide calls `ReaderController.pauseForBackground()` (position saved first, Play resumes).
Tests: `settings_background_test.dart` (old file loads, persistence), `reader_controller_test.dart` (pause on hide).
Not verified: real lock-screen behaviour, OEM battery killers, notification controls after the pause (phone only).
Limit: Android decides whether a foreground service survives; "Allowed" only asks the OS to be lenient.

## 2. TTS engines and model management: DONE for Piper/Kitten/Kokoro/Supertonic; Pocket held back (see tts-engines.md)
Exists: `VoiceModel {kokoro, kitten, piper, supertonic}`; `voice_catalog.dart` (Alan, Norman, Sam/Ava, Michael,
3 Telugu); `voice_pack.dart` downloads from Hugging Face with progress; `custom_voice.dart` accepts HF links
(Kitten/Kokoro/Piper); `tts_engine.dart` loads one model in an isolate; `voice_picker.dart`, `voices_screen.dart`,
`voice_card.dart`. Delete exists in the picker.
Findings:
- Piper and Kokoro: shipped, curated. Kitten: engine code works but there is **no curated Kitten voice**; only reachable
  via a pasted HF link. Needs a catalog entry (repo/file list must be confirmed against the real HF repo, not guessed).
- Pocket TTS: `sherpa_onnx` 1.13.8 exposes `OfflineTtsPocketModelConfig` and `referenceAudio` (Dart API, 12 hits in
  `tts_config.dart`), so synthesis is plausible without upgrading. Unverified: model repo and file names, int8 size,
  speed on a phone, whether the Android arm64 and Windows native libs include it. It must not be listed until a real
  synthesis has run on both platforms.
- Voice cloning: exposed through `referenceAudio` only. Needs recording/import UI, consent copy, a latency test on a
  phone. Do not advertise until tested.
- Existing Alan installs live under `voices/vits-piper-en_GB-alan-medium`; any new layout must keep reading that folder.
- Audio cache is stamped with a `voice` marker per chapter; a new engine/voice id must not collide with existing ids.
- `sherpa_onnx` upgrade is NOT needed for this and stays pinned (AGENTS rule 9).
Plan: add `engine` grouping on top of the existing catalog (no rewrite), Kitten + Pocket entries gated by a
"verified on this platform" flag, per-voice size/language/status, retry/delete, one engine loaded at a time (already true).

## 3. Settings reorganisation: DONE (see tts-engines.md)
Exists: `settings_screen.dart` (469 lines) already has headed sections (`_Section`): appearance, background playback,
smart features, etc.; voice management lives in `voices_screen.dart`/`voice_lab_screen.dart`; speed in a sheet and
`Settings.speed`. Pause duration/sentence behaviour: confirm where exposed (utterance pauses are fixed in
`utterances.dart` and changing them bumps `audioFormat`).
Plan: group into TTS Engine / Playback / Background Playback / Storage and Downloads / Voice Management without
duplicating existing controls. Storage needs sizes for voices and the generated-audio cache (Voice Lab has a clear
button, no sizes).

## 4. Web novel chapter list and index: DONE in code (device check pending)
Implemented: `lib/web/toc_discoverer.dart` (heuristic link-list / JSON-LD / pagination / browser fallback; the optional AI hook returns only a link),
`Library.applyToc` (append-only merge), optional `Book.tocUrl` / `tocCheckedAt` and `ChapterRef.number` JSON fields,
`WebChapterSource.refreshIndex` + one background discovery per book + index re-read when playback runs past the end (next-link stays the fallback),
`ChapterIndexList` widget (lazy fixed-extent rows, filter, go to, current, prev/next, read tick) used by `BookIndexScreen`, Refresh action.
Known limits: books started mid-novel list only that chapter onward (inserting earlier chapters would renumber cached text/audio/bookmarks);
`<select>`-style paginators and TOCs that need a login are not handled; no live-site verification yet; the AI link hook is
not wired to a provider (`askAiForTocLink` is null in `AppServices`); a failed first discovery is not retried automatically
(use Refresh). Original notes follow.
Exists: `WebChapterSource` finds new chapters **only by following "next"** from the last chapter (`chapter_source.dart`);
`ChapterRef{url,title,skippable}`; `BookIndexScreen` (314 lines, used for PDF/EPUB) with current-chapter jump,
filter, status marks, Resume. Library JSON stores chapters inline.
Gaps: no table-of-contents discovery for web books, no stored order/number metadata, no refresh, no lazy pagination.
Constraints: sources are arbitrary sites; `site_recipes.json` learns per-site patterns; the AI must never return story
text (rule 6) and must keep an offline heuristic fallback (rule 7). TOC discovery should be a new heuristic first
(link lists on the novel's index page, rel=next/prev, JSON-LD), with the AI finder returning links only, as today.
Risks: sites with thousands of chapters paginate their TOC; some load it by JS (`browser_fetcher`); Cloudflare pages
may block plain HTTP. `Book` JSON must stay backward compatible (new fields optional; old books keep next-link mode).
Test needs: fixtures for small, paginated, JS-rendered and 1000+ chapter indexes (HTML fixtures, no live network in CI).
