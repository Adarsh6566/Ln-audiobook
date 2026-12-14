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
- **WAV and MP3.** The first version took WAV only because the app had no decoder (`just_audio` plays but cannot return samples), so MP3 was recognised and refused. The picker filter and the text were never the cause. MP3 is now decoded by `glint_audio_pure` 0.7.0 (see "MP3 import" below); M4A/AAC, FLAC, Ogg, AIFF, WebM, AMR and WMA are still recognised from their bytes and refused with "export it as an MP3 or WAV".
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
Everything on a phone: model download, load, speed and memory of cloning, file picking of a WAV or MP3 from phone storage (MP3 decoding is pure Dart, so it should behave as on Windows, but speed and memory of the decode on a phone are unmeasured), preview playback, notification/background playback with a cloned voice, whether chapters stay in step. Windows UI smoke tests could not build here (NuGet), so the screen was verified by widget tests only.

## MP3 import (added 2026-12-15, on main 0.7.0+16)
**Root cause of "MP3 is rejected":** `decodeWav` was the only decoder, and `sniffOtherFormat` turned MP3 into a "convert to WAV" error. Fixing it needed a decoder, not a different file filter.

### Decoder choice (pub.dev, checked 2026-12-15)
1. **Pure Dart (preferred): `glint_audio_pure` 0.7.0, MIT, no dependencies, no native code. Chosen**, pinned to the exact version (young package: 0 likes, first published months ago). The only other pure-Dart candidate, `mp3` 0.0.1, is an empty stub (about 34 lines, no decoder), so it was rejected. I read `mp3_decoder.dart` and ran it. Against LAME-encoded files (independent encoder) it reconstructs the source at 24 to 30 dB SNR with the expected encoder delay (1105 samples for plain LAME output), for 32/44.1/48 kHz, mono and stereo; real MP3s from other encoders (VS Code and CapCut sound files, 44.1/48 kHz, joint and plain stereo) decode at plausible length and level in under 0.1 s. Decoding took 30 to 75 ms per second of audio in the probe (1 to 3 s files, desktop CPU; phones unmeasured).
2. Already in pubspec (`just_audio`, `media_kit`): play only, cannot return samples. `sherpa_onnx`: no decoder.
3. Native, not used: `audio_decoder` 0.8.1 (MediaCodec / Media Foundation plugin; would also give M4A/AAC but cannot be verified on a phone here and adds a native plugin), `audio_decode` 1.3.6 (C via FFI native-assets hooks; needs a C toolchain in the Android build, risky under AGP 9), `hum_codecs` (Rust). They remain the route to M4A/AAC if wanted later.

No other dependency changed (`sherpa_onnx`, `just_audio*`, `flutter_inappwebview` untouched). Nothing is uploaded; decoding is local.

### What the decoder does not do, and what the app does about it (`lib/audio/audio_decode.dart`)
The package decodes **MPEG-1 Layer III only** and silently skips every other frame, keeps all samples in a boxed `List<double>` (about 24 bytes per sample) and swallows corrupt frames. So the app first walks the frames itself (`scanMp3`):
- **MPEG-2 / 2.5 MP3 (24, 22.05, 16, 12, 11.025, 8 kHz) is refused** with "This MP3 is recorded at 22.05 kHz ... export as WAV or an MP3 at 44.1 kHz". Without this check the decoder returned nothing or noise (seen in a probe). These low rates are the main remaining gap: some voice-memo apps and old encoders produce them. Supporting them means porting the MPEG-2 LSF tables and scalefactor parsing, not done.
- Layer I/II, AAC (ADTS), protected M4A (`M4P`), WMA, M4A, FLAC, Ogg etc. are refused with their own message; none is decoded.
- Length is measured from the frames: over 5 minutes is refused; only the first 60 s are decoded (memory), of which at most 20 s of speech is kept.
- A first frame must be confirmed by a second one, ID3v2 tags (including fake sync bytes inside them) are skipped, a stray `FF Ex` in noise is not an MP3.
- Truncated or damaged-in-the-middle files decode the usable part and the usual checks judge it (for example "Only 1.0 seconds of speech"); fewer than 4 intact frames is "damaged or cut off". Decoder exceptions become a plain error, never a crash.
- Output goes through the unchanged `analyze` / `validate` / `prepare` (mono, 24 kHz, trim, normalise). The picked file is never modified; the processed 24 kHz WAV is what the profile stores, as for WAV imports.

### Tests
`test/audio_decode_test.dart` (MP3 fixtures made with LAME, see `test/fixtures/voice_mp3/` and `tool/make_mp3_fixtures.py`: mono 44.1k/64 kbps, stereo 44.1k/128, stereo 48k/192, mono 32k/48, plus MPEG-2/2.5 files at 22.05, 16 and 11.025 kHz that must be refused; pitch check at 140 Hz, duration, same preparation path, hash stability, truncated, corrupt, garbage, empty, ID3, Layer II, AAC, DRM M4A, WMA, over-5-minutes, 60 s cap), additions to `voice_cloning_widget_test.dart` (an MP3 imports and becomes a voice; a 22.05 kHz MP3 is refused with advice; explainer text) and the existing WAV tests unchanged. The gated `clone_synthesis_test.dart` also has an MP3 path: `CLONE_DUMP=<dir>` writes `alan.wav`; `tool/wav_to_mp3.py` makes `alan.mp3` (44.1 kHz, 96 kbps); `CLONE_MP3=<dir>/alan.mp3` clones from it with Pocket and speaks. Run on Windows 2026-12-15: MP3 clip 16.22 s vs WAV clip 16.20 s, speech 2.3 s generated in 0.6 s.

### Awaiting device verification
Everything on a phone: picking an MP3 from Android storage (the picker filter now lists `wav`, `mp3`; content-URI reads were already used for WAV), the pure-Dart decode time and peak memory of a 5-minute stereo file on a mid-range phone, and a cloned voice from an MP3 speaking. Not checked here: MP3s with a partial first frame from streaming rips, variable-bit-rate files with a broken Xing header, free-format MP3, and listening to the result.
