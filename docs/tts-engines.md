# TTS engines, voice management and Settings

Status at 2026-12-14 (branch `claude/frosty-lamarr-76fb4f`). Companion to `docs/AUDIT-audio-and-chapters.md` sections 2-3.

## What the user sees
- **Voices screen** (`lib/ui/voice_picker.dart`, `VoiceListView`): voices grouped by engine in the order Piper, Kitten, Kokoro, Supertonic. An "Active voice: X, <engine> engine, <language>" banner sits on top; the active row also carries an "Active" chip.
- Each row: language, download size (from the catalog), real bytes on disk when installed, live "Downloading NN% of S MB" with a cancel button, **Retry** after a failed download, and **Delete download** (confirms when the download is shared, e.g. Sam/Ava). Nothing downloads until the user taps.
- Only the selected voice's engine is loaded (`VoiceService` keeps one `TtsEngine`; switching voice disposes the old one first). Nothing in this change loads a second model.
- **Settings** (`lib/ui/settings_screen.dart`): TTS engine, Playback, Reading, Appearance, Background playback, Smart features, Storage and downloads, Voice management, Help and about. Storage shows voice-download size (each pack once, plus shared pronunciation data) and generated-audio cache size with Clear (one shared implementation, `clear_audio.dart`, also used by Voice Lab). Controls were moved, not copied; `settings.json` is unchanged (no new keys).

## Compatibility
- Alan is still `vits-piper-en_GB-alan-medium`; saved `voiceId`s are unchanged; unknown ids fall back to Alan (`test/tts_engines_test.dart`).
- `VoiceModel` gained `pocket` at the end; `byName` loading of custom voices is unaffected. `Voice.referenceFile`/`phoneChecked` have defaults. No speech text, splitting or pause change, so `Library.audioFormat` is not bumped.
- `sherpa_onnx` stays 1.13.8.

## Engines and sources (each repo/file list read from the live Hugging Face API on 2026-12-14)
| Engine | Voices | Source |
|---|---|---|
| Piper | Alan, Norman, 3 Telugu | unchanged |
| Kitten | Finn, Jude, Wren (Nano int8, 28 MB); Finn (Mini) (82 MB) | `csukuangfj2/kitten-nano-en-v0_8-int8` (`model.int8.onnx`, `tokens.txt`, `voices.bin`); `csukuangfj2/kitten-mini-en-v0_8` (`model.onnx`, `tokens.txt`, `voices.bin`) |
| Kokoro | Michael | unchanged |
| Supertonic | Sam, Ava | unchanged ("stays as it is") |

The repos also contain `espeak-ng-data/`; the app does not download it and uses its shared copy, as for Piper.

### Kitten speakers
The model has 8 numbered speakers, no names. The `voices.bin` order does not match the upstream alias list (checked: speaker 1 is not the lowest). Speakers were chosen by measuring median pitch of one passage on both models (same order on Nano and Mini): 2 lowest (~112-117 Hz), 4 mid-low (~150-155 Hz), 7 highest (~253-264 Hz). "Male/female" is inferred from pitch only; names (Finn/Jude/Wren) are the app's own. Nobody has listened to them for naturalness in this pass.

### Verification done on Windows
`flutter test test/tts_engine_test.dart` with the packs in `C:/Users/DELL/dev/test-assets` ran a real synthesis for every catalog voice including the four Kitten voices (first sentence 0.5-0.9 s, 2.5-2.9 s of audio, non-silent) and the Telugu no-crash check. **Android: not run** (voices carry `phoneChecked: false`; the list says so on phones).

## Pocket TTS: not offered
- Engine plumbing is in (`VoiceModel.pocket`, file lookup, reference clip, config). With the int8 package from `csukuangfj2/sherpa-onnx-pocket-tts-int8-2026-01-26` (files `lm_flow.int8.onnx`, `lm_main.int8.onnx`, `encoder.onnx`, `decoder.int8.onnx`, `text_conditioner.onnx`, `vocab.json`, `token_scores.json`; ~198 MB) a real synthesis ran on Windows (24 kHz, ~1 s for ~4 s of audio, non-silent) using `test_wavs/bria.wav` as the reference.
- **Blocker 1 (no default voice):** without a reference clip sherpa-onnx logs `reference_sample_rate 0 is invalid` and returns no audio. So every Pocket voice is a clone of a clip; there is no "plain" Pocket voice to list.
- **Blocker 2 (clips):** the only clips in the repo are `test_wavs/*` from a third party's test audio; their licence for use as a shipped narrator was not assessed. The repo README points to CC-BY-4.0 for the weights.
- **Blocker 3:** nothing checked on Android (speed, memory, native libs); intelligibility was not listened to.
- Cloning from a user's own recording (consent copy, import/record UI, phone latency) is therefore also not exposed. `pocketVoicesEnabled = false` in `lib/tts/engines.dart` hides the group; `test/tts_engine_test.dart` ("Pocket speaks…", gated on the package being in `VOICE_TEST_DIR`) re-checks the engine.
- To enable later: add a curated `Voice` with `referenceFile`, ship/choose a licensed clip, verify on a phone, flip the flag.

## Tests
`test/tts_engines_test.dart` (catalog, grouping, locating Kitten/Pocket files, download failure → Retry, text served as a model, delete and sizes, settings back-compat, storage helpers), `test/voice_list_widget_test.dart` (voice list), gated `tts_engine_test.dart`. Widget tests are in their own file because `testWidgets` replaces `HttpClient`, which breaks the real-socket download tests.

## Not verified / open
- Windows UI smoke tests could not build on this machine (NuGet not found for `flutter_inappwebview_windows`).
- Android install of Kitten, the new list on a phone.
- Existing golden tests fail without baseline images in the repo (10 failures, unrelated).
