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

## Garbled cloned narration: investigation and fixes (2026-12-15, branch `claude/nervous-swirles-fdb2c0`)

The user heard garbled, unclear narration from a cloned voice on an Android phone. **I cannot listen and have no phone here; nothing below says the output now sounds natural.** What follows is what was measured on this Windows PC, which defects it found, what was changed, and what still needs ears.

**Honest summary.** With clean references (Alan and Norman, and a clean human studio clip) the Windows pipeline produced intelligible speech: Whisper-tiny word error rate on lines over 20 characters was 7.5 % (Alan clone) and 10 % (Norman clone), against 4 % and 11 % for the same two voices spoken by Piper itself. So no stage was broken outright on Windows. The defects found are real but smaller than "garbled", and none is specific to Android. I **could not reproduce the garbling** and I **cannot name the cause on the phone**. Not ruled out and not measurable here: Android arm64 numerics of the int8 Pocket model, the phone's decode of the WAV, and the user's actual recording (noisy, reverberant, MP3 compressed). The first of those would need a device run.

### Harness
`test/clone_quality_test.dart` (gated: `CLONE_QUALITY=<out dir>`, Pocket + Alan + Norman in `VOICE_TEST_DIR`; optional `CLONE_ASR=<Whisper tiny.en dir>`, `CLONE_HUMAN=<a human WAV>`). It runs sherpa directly so it can vary steps, temperature, reference rate and cap, records duration, level, clipping, spectral flatness, repeat score, longest gap and the recogniser's transcript for every line, and writes the WAVs for offline analysis. Pick an experiment with `--plain-name` (`base`, `human`, `steps`, `temp`, `refs`, `unpunctuated`, `short`, `extremes`, `frames`, `engine:`, `piper`). The metrics live in `lib/audio/speech_check.dart` (pure, unit-tested). Whisper tiny.en (`csukuangfj/sherpa-onnx-whisper-tiny.en`, int8, 103 MB) sits in `C:/Users/DELL/dev/test-assets/asr-whisper-tiny-en`, outside the repo; it was downloaded for this measurement only. A streaming zipformer recogniser was tried first and discarded: it dropped the first word of Piper's own clean speech too, so its errors said nothing about Pocket. Whisper is a far better judge but still a small model: differences of a few points between runs of 12 lines are noise. References are made from Alan and Norman; the Kyutai `test_wavs/bria.wav` was used **only as a local measurement input** (a human recording), never shipped.

### (a) Reference preparation (`prepare`, `resample`)
| Check | Result |
|---|---|
| Real resampling, not a relabelled rate | 8, 16, 22.05, 44.1, 48 kHz → 24 kHz: output length exactly 48 000 samples for 2 s (ratio 1.000), 1 kHz tone comes out at 1000.1 Hz, level unchanged (rms 0.3535 = 0.5/√2). |
| Aliasing | 15 kHz at 44.1 kHz comes out at −61 dB (not folded to 9 kHz); 13 kHz at 48 kHz (inside the transition band) −31 dB. |
| Format Pocket expects | `readWave` gives mono Float32 in [−1, 1] and the rate from the WAV header (24 000, correct units, Hz); sherpa 1.13.8 resamples itself if it differs. `prepare` output: mono, 24 kHz, peak 0.708 (−3 dBFS), 16-bit grid, ≤ 20 s, fades at both ends. A 20 s clip printed no "only the first N seconds" warning. |
| Reference length | 4, 8, 12 and 20 s clips of the same voice: WER on long lines 7.7 %, 5.4 %, 7.2 %, 6.0 % (all within noise). No length effect measured. |
| **Stereo mixdown** (defect found, fixed) | Averaging channels cancels a voice whose channels are out of phase (two microphones, an inverted export): the clip came out silent. `DecodedAudio.mono` now falls back to the loudest channel when the average is more than 6 dB below it. Correlated stereo is unchanged. |
| **Noise and room in the reference** (measured, partly fixed) | Pocket copies the acoustics of its reference. Hiss at 15 dB SNR raised the spectral flatness of every cloned sentence from 0.001 to 0.035 (35×), at 8 dB to 0.083 (80×); a synthetic 0.5 s room raised it to 0.02 and the word error rate on all lines from 9 to 18 % to 31 to 41 %. Noise reduction (`lib/audio/denoise.dart`, spectral subtraction, only when the clip's loud-to-floor ratio is under 25 dB) cut the carried-over hiss by 58 % (15 dB) and 74 % (8 dB); **word error rate did not improve measurably** (n = 12, within noise). Reverb is not reduced: an attempted echo detector (time for the level to fall 12 dB) was calibrated on one clip and failed on a second synthetic room, so it was dropped rather than shipped unreliable. |

### (b) MP3 path
Not done. There is no MP3 encoder on this PC and `pip install lameenc` was refused by the sandbox, so I could not make a *speech* MP3 from a known WAV, and could not compare a WAV reference with an MP3 reference of the same audio. What exists: the earlier session's LAME-encoded tone fixtures decode at 24 to 30 dB SNR against their source with the expected encoder delay, and decoded real MP3s have plausible level; that decoder has **not** been validated on speech with short blocks or joint stereo against an independent decoder. Needs: an encoded speech clip (or `tool/wav_to_mp3.py` where lameenc is installed) and `CLONE_MP3` in `clone_synthesis_test.dart`.

### (c) Inference
sherpa 1.13.8 generation config, as passed: `numSteps` 5 (sherpa's default; the Pocket tuning map has no override), `speed` 1.0, `referenceAudio` Float32 in [−1, 1], `referenceSampleRate` the file's real 24 000. The native library also reads `temperature`, `max_frames`, `frames_after_eos` and `max_reference_audio_len` from `extra` (found by reading the DLL; `max_frames` was verified to cap length). sherpa caches the voice embedding per reference (capacity 50), so the reference is encoded once, not per sentence (first sentence of a new reference costs about 0.7 s extra). The model samples, so identical calls differ.

Whisper WER on the 9 lines over 20 characters, one voice, one run per setting:

| Setting | WER | Note |
|---|---|---|
| `numSteps` 1 / 2 / 3 / 5 (default) / 8 / 12 | 7.0 / 4.6 / 4.5 / 7.5 / 7.0 / 12.4 % | No trend beyond noise; speed 216 to 256 ms of work per audio second. Unchanged. |
| `temperature` 0.0 / 0.3 / 0.5 / 0.7 / 1.0 | 7.9 / 4.9 / 6.1 / 11.2 / 9.4 % | Lower may help; **n too small to change the default.** Candidate for a listening comparison. |

**Rate of bad outputs.** Closed (full-stop) lines of 7 to 300 characters: no runaways in about 580 generations except one: `No.` (3 characters) once returned 38.4 s of audio in 4 tries (Whisper WER 7.0). Unpunctuated lines: 3 runaways in 48 (`Chapter three` 3.4 s twice, 27.8 s once); that is why the app closes sentences. The old guard then *cut* a runaway to `2 + 0.2 × chars` s: a 3 character line became 2.6 s of the first moments of babble, which was written to the cache and replayed forever.

**One and two word lines are unreliable** (not a runaway, a wrong first word): `Oh, God.` and `Hello world.` were mis-heard in 11 of 25 runs each (heard as `So God`, `in the world`…); Piper control: 0 of 10 for both (`No.` is mis-heard by Whisper for both voices, so it says nothing). The app already never sends a sentence of two words or fewer alone (`speechUnits`), except a chapter heading; `Chapter three` was fine in 25 of 25. 3 to 6 word lines: 3 to 11 % bad. A higher merge threshold for clones would change `speechUnits` and `Library.audioFormat` for every voice, so it was **not done**; it is a candidate if listening shows short lines are the problem.

### (d) Post-processing
| Check | Result |
|---|---|
| Rate label | `TtsEngine` reports 24 000 from `tts.sampleRate` and every generation returned 24 000; `writeWav` writes the result's rate; tested (`test/wav_integrity_test.dart`): header rate 24 000, byte rate 48 000, mono, 16-bit. Not a pitch shift. |
| **Limiter distortion** (defect found, fixed for clones only) | Pocket output peaks stand 15 dB above its average (rms −19.6 dB, peak 0.56). `normalizeLoudness` therefore needed +10 dB (mean gain 3.0 to 3.4) and pushed 11 % (Alan clone) to 21 % (Norman clone) of the samples into the limiter, by up to 9 dB, leaving the limited speech only 12.9 to 18.0 dB above its own distortion. Piper has the same issue (14.2 dB for Norman, 20.7 for Alan). With `fitPeaks` (gain held so the loudest 0.1 % of samples reach the −1 dB ceiling) the distortion was 26 to 28 dB below the speech, for a speech level 2 to 3 dB lower (−14.9 and −16.4 dB instead of −12.9 and −13.7). Applied to **cloned voices only**; presets keep their exact previous level (tested equal). Presets would benefit from the same change, but "other voices unchanged" was a requirement. |
| Sentence joins | Pocket output starts with real signal at sample 0 (about 0.07 rms in the first 10 ms, smoothly ramped, not a DC step) and ends at −60 dB or lower. No click, DC offset or low-frequency thump was measured at the joins (first 40 ms: under 2 % of energy below 150 Hz; mean DC −0.0001). Overlap: none (files are played in sequence). |
| Cache reuse | Before: any file over 44 bytes was reused, so a truncated or wrong-rate WAV was played. Now `wavSeconds` requires a complete 16-bit mono PCM file of the voice's rate whose declared length equals its size; otherwise it is regenerated (tests: cut at several points, header only, junk, other rate). The chapter's voice stamp already contained the voice id, which for clones contains the sample's hash, so a different recording never reuses audio. The stamp for clones now also carries `cloneAudioRevision` (2), because the fixes above change what a clone's audio is. |

### (e) Playback path
Not measured. Both players read the identical canonical WAV (checked by the header test). just_audio on Android vs media_kit on Windows decoding the same file: awaiting the device.

### Fixes made (all measured above)
1. **Runaway/silent output**: native `max_frames` cap per line (about 2× real speech; a 5 character line can cost at most 2 s of work instead of 10 s or more), then up to 3 attempts, keeping the old cut only as the last resort (`clone_guard.dart`, `tts_engine.dart`). Through the app's own engine path: 125 runs of `No.`, `Oh, God.`, `Yes.`, `Chapter three`, `Hello world`: longest result 1.61 s, longest work 540 ms, no runaway.
2. **Limiter distortion on clones** (`fitPeaks`).
3. **Reference**: stereo cancellation fixed; stationary noise reduced when the clip is noisy.
4. **Cache**: incomplete or foreign WAVs are not reused; clone audio is stamped with a revision.

Existing clone profiles stay valid: their stored `sample.wav` and id are untouched (the noise reduction applies to *new* imports). **Cached audio of cloned voices regenerates once** (the new stamp); `Library.audioFormat` is not bumped and Piper, Kitten, Kokoro and Supertonic audio is untouched: a before/after fingerprint of every catalog voice (`test/engine_fingerprint_test.dart`, `ENGINE_FP=<file>`) gave identical sample rates and lengths within the run-to-run spread (Supertonic identical to the sample; Piper ±2 %, Kokoro and Kitten ±0.4 % between two runs of either build).

### Awaiting listening (Android phone and Windows)
Make a clone from your own voice (quiet room, 15 s, close to the microphone) and, on the same phone, one from a deliberately bad take (kitchen, echoey). Use the voice for a chapter with these lines, in this order, and note anything marked:
1. `The rain had not stopped for three days.` (first word complete? no thump or breath before it)
2. `Nobody answered when he called out, and the house stayed quiet.`
3. A 250 to 300 character sentence (listen for drifting speed, slurring or fading towards the end).
4. A line of dialogue with a short sentence in it, `"Wait," he said. "Not yet."`
5. A chapter heading such as `Chapter 3`.
Listen for: hiss or room sound that is not in the story, a rough or crackling tone on loud syllables (the limiter), a wrong or extra first syllable, a sentence that ends too soon or trails off, and a different pitch or speed from the preview. Compare with the same lines in a preset voice. Then say which of the two takes sounds worse: a much worse bad take points at the reference; both bad points at the phone's model run or playback.

### Measured and not changed (candidates)
`temperature` 0.3 to 0.5 may be cleaner than 0.7 (n too small); a larger merge threshold for short sentences for clone voices; the same peak fitting for preset voices.
