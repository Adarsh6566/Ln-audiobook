# Voice cloning (item 3)

Status 2026-12-15, branch `claude/great-lichterman-bfec24`. Built on `main` 0.6.0+15. `sherpa_onnx` stays 1.13.8.

## Investigation result

### Which engines can clone
sherpa_onnx 1.13.8's Dart API (`OfflineTtsGenerationConfig.referenceAudio` / `referenceSampleRate` / `referenceText`; model configs in `tts_config.dart`):

| Engine | Clones from a clip? | Verdict |
|---|---|---|
| **Pocket TTS** (Kyutai, ONNX export) | Yes. The model has *no* default voice: every request needs a reference clip, otherwise sherpa logs `reference_sample_rate 0 is invalid` and returns nothing. | **Used.** Ran on Windows (below). |
| ZipVoice (`OfflineTtsZipVoiceModelConfig`) | Yes in principle (zero-shot, flow matching), and it also needs the clip's *transcript* (`referenceText`). | **Not evaluated, not wired.** I could not find a sherpa-onnx-packaged ZipVoice repo on Hugging Face under `csukuangfj`, `csukuangfj2` or `k2-fsa` (searched 2026-12-15; only `k2-fsa/ZipVoice` exists, which is the PyTorch release, not an ONNX package for sherpa). Without a verified repo and file list I did not guess names. It is also Chinese/English and flow-matching models are slow on a phone. |
| Piper, Kitten, Kokoro, Supertonic, Matcha | No. They have fixed speaker tables / style files; the config has no clip input for them. (Supertonic has `voiceStyle`, a precomputed style vector, but there is no API here to derive one from a recording.) | Not cloning engines. |

### Pocket model: files and sizes
Repo `csukuangfj2/sherpa-onnx-pocket-tts-int8-2026-01-26`, file list and sizes read from the Hugging Face API on 2026-12-15:

| File | Bytes |
|---|---|
| `lm_main.int8.onnx` | 76,341,079 |
| `encoder.onnx` | 72,713,165 |
| `decoder.int8.onnx` | 22,693,618 |
| `text_conditioner.onnx` | 16,388,343 |
| `lm_flow.int8.onnx` | 9,962,530 |
| `token_scores.json` | 123,616 |
| `vocab.json` | 69,478 |
| **Downloaded by the app** | **≈198.3 MB** |
| (`test_wavs/*` ≈ 4.9 MB, `LICENSE`, `README.md`) | not downloaded |

Licence per the repo README: weights CC-BY-4.0 (inherited from `kyutai/pocket-tts`), code Apache-2.0; ONNX export by KevinAHM. CC-BY needs attribution: it is in the Voice cloning screen. The repo's `test_wavs` (third-party test audio) are **not** shipped or used as a voice.

### Measured on Windows (this PC, 4 threads, `test/clone_synthesis_test.dart` and a one-off probe)
- Model load: 0.6 to 1.0 s. Memory: +≈300 MB resident after loading (process RSS delta measured around engine start; peak of the whole test process ≈760 MB). Not compared against the preset voices.
- Speed: real-time factor 0.25 to 0.35 (3 to 4 times faster than real time) on 1 to 9 s sentences. The first sentence with a new 20 s reference costs ≈0.7 s total (the voice embedding is cached per reference by sherpa).
- Output: 24 kHz mono; stable non-silent audio with references made from Alan and Norman (the test checks the two clones differ).
- **Hazard found:** text with **no closing punctuation** is sometimes never "finished" by the model. Three identical calls of `Hello world` returned 1.8 s, 4.7 s and 37.7 s (10 s CPU); `Hello world.` was a steady 0.7 s every time. The app therefore closes every request with a full stop and cuts any answer longer than `2 + 0.2 × chars` seconds (`lib/tts/clone_guard.dart`; verified by 4 repeated unpunctuated calls in the gated test). Because this only changes the text sent to the model for cloned voices, `Library.audioFormat` is **not** bumped.
- Short lines are plausible but terse (`Yes.` 0.6 s).

### Not checked
- **Android**: speed, memory, whether the arm64 native libs run Pocket, battery. The voice list marks cloned voices "not yet checked on phones". At 300 MB extra and ≈0.3 RTF on a fast PC, a mid-range phone may be 3 to 6 times slower, i.e. possibly slower than real time; only a device run can say.
- Whether a clone *sounds like* the speaker: nobody has listened. The tests prove the reference changes the output, not that it resembles the voice.
- Recording quality in the wild (phone microphones, voice-memo apps).

## What was built
- **Import only.** WAV via `file_picker` (already a dependency). No recorder package is a dependency, and adding one means a microphone permission, Android and Windows plugins and a consent/permission flow that cannot be verified here; the screen tells people to record in any voice-memo app and export WAV.
- **WAV only, on purpose.** There is no audio decoder in the app (`just_audio` plays but cannot return samples). MP3, FLAC, Ogg, M4A, AIFF, WebM and AMR are recognised from their bytes and refused with "convert it to a WAV file". Decoding them on Android could use `MediaExtractor`/`MediaCodec` through a MethodChannel and on Windows Media Foundation; both are native code that cannot be verified here, so they are the obvious next step, not a gap hidden by a flag.
- `lib/audio/voice_sample.dart` (pure): `decodeWav` (8/16/24/32-bit PCM, 32/64-bit float, extensible headers, bad data sizes, ≤5 min), `analyze`/`validate` (silence, speech length, clipping, noise), `prepare` (mono, windowed-sinc resample to 24 kHz, DC removal, silence trim with margin, 20 s cap, fades, peak −3 dBFS, 16-bit grid, hash).
  - Blocking: peak < 0.01; < 3 s of speech; > 2 % clipped samples; SNR < 8 dB. Advice only: < 8 s of speech; > 0.2 % clipped; SNR < 15 dB; mostly silence.
- `lib/tts/clone_profiles.dart`: profiles in `<app support>/voice_clones/<id>/{sample.wav,profile.json}`, atomic writes, `profile.json` last. Loading never throws: missing/altered/corrupt samples (checked against the stored hash) show as "Damaged" and are not offered as voices; uncommitted folders are removed.
- Voice id `clone-<8 hex>-<12 hex hash>`: cannot equal a preset id (`alan`, `kitten-*`, `<pack>#n`); changes if the sample changes (so cached chapter audio, stamped with the voice id, is never reused for another clip). Rename keeps the id.
- Profiles join `Settings.allVoices` (not saved in `settings.json`), so selecting them, the per-book voice, the sentence cache and the chapter voice marker work exactly as for presets. They show in the voice list under **Pocket**; that group exists only when a profile does. `Voice.referencePath` (new, optional) points at the sample; `VoiceStore.locate` fails with a clear message if the file is gone.
- The cloning model is a normal pack download (`pocketPack` in `voice_catalog.dart`), shown once, shared by all profiles, with progress/cancel/retry through the existing installer. Deleting a cloned voice deletes the profile only; the model is deleted from the Voice cloning screen. Storage in Settings counts it.
- UI: Settings → Voice management → **Voice cloning** (one entry; nothing duplicated). Explainer with consent checkbox (own voice or permission), recommended length/quality/format, file picker, validation messages, name dialog, list with hear recording / try this voice / use as narrator / rename / delete, and a "what to expect" panel (English only; slower and heavier than presets; imitation, not perfect; speed handled by the player as for other voices).
- Preview: "Try this voice" uses a throwaway engine (the running engine is stopped first, one model in memory) and the single `AudioPlayer`, like Voice Lab.
- Offline after creation: the only network use is the model download. The recording and the stored clip never leave the device.

## Limits stated to the user
English only (Telugu text is skipped by the existing `canSpeak` guard); an imitation, not a copy; ≈198 MB model, ≈300 MB RAM while speaking; slower than presets; phones unmeasured.

## Tests
`voice_sample_test.dart` (decode formats, refusals, validation, prepare, resampler on generated WAVs), `clone_guard_test.dart`, `clone_profiles_test.dart` (store, corrupt/missing files, id rules, `locate`), `voice_cloning_widget_test.dart` (consent, rejected recordings, create/hear/rename/delete, damaged profile), gated `clone_synthesis_test.dart` (needs Pocket, Alan and Norman in `VOICE_TEST_DIR`; builds its own recordings from Alan and Norman). Run it on Windows with the usual `onnxruntime.dll` pinning (done inside the test).

## Awaiting device verification
Everything on a phone: model download, load, speed and memory of cloning, file picking of a WAV from phone storage, preview playback, notification/background playback with a cloned voice, whether chapters stay in step. Windows UI smoke tests could not build here (NuGet), so the screen was verified by widget tests only.
