/// The voices the app offers, picked by measurement (pitch steadiness and
/// speed on the same passage; see the audition notes in the project memory).
/// All download from Hugging Face as plain files — no unpacking on the phone.
library;

import 'voice_pack.dart';

const _supertonic = VoicePack(
  id: 'supertonic-3',
  model: VoiceModel.supertonic,
  sizeMb: 145,
  hfRepo: 'csukuangfj2/sherpa-onnx-supertonic-3-tts-int8-2026-05-11',
  files: [
    'duration_predictor.int8.onnx',
    'text_encoder.int8.onnx',
    'vector_estimator.int8.onnx',
    'vocoder.int8.onnx',
    'tts.json',
    'unicode_indexer.bin',
    'voice.bin',
  ],
);

VoicePack _piper(String voice, {int sizeMb = 61}) => VoicePack(
      id: 'vits-piper-$voice',
      model: VoiceModel.piper,
      sizeMb: sizeMb,
      hfRepo: 'csukuangfj/vits-piper-$voice',
      files: ['$voice.onnx', 'tokens.txt'],
    );

/// Telugu (India) voices from the IIT Madras IndicTTS project, as published
/// by the Piper project. The installer converts them for sherpa-onnx, and
/// adds the Telugu pronunciation dictionary the app doesn't ship.
VoicePack _teluguPiper(String name) => VoicePack(
      id: 'piper-te_IN-$name-medium',
      model: VoiceModel.piper,
      sizeMb: 61,
      hfRepo: 'rhasspy/piper-voices',
      hfPath: 'te/te_IN/$name/medium',
      files: ['te_IN-$name-medium.onnx', 'te_IN-$name-medium.onnx.json'],
      rawPiper: true,
      espeakVoice: 'te',
      language: 'Telugu',
      espeakFiles: const {
        'te_dict': 'https://huggingface.co/csukuangfj/kokoro-multi-lang-v1_0/'
            'resolve/main/espeak-ng-data/te_dict',
      },
    );

/// Kokoro v1.0 from Hugging Face. Installs made by app 0.1/0.2 (from the
/// GitHub archive, same folder name) are found and reused as they are.
const _kokoro = VoicePack(
  id: 'kokoro-int8-multi-lang-v1_0',
  model: VoiceModel.kokoro,
  sizeMb: 150,
  hfRepo: 'csukuangfj/kokoro-int8-multi-lang-v1_0',
  files: ['model.int8.onnx', 'voices.bin', 'tokens.txt', 'lexicon-us-en.txt'],
);

/// KittenTTS v0.8, repackaged for sherpa-onnx by the sherpa-onnx author
/// (checked against the repo file lists on 2026-12-14). The pronunciation
/// data inside the repos is not downloaded: the app's shared copy is used.
VoicePack _kitten(String id, String model, int sizeMb) => VoicePack(
      id: id,
      model: VoiceModel.kitten,
      sizeMb: sizeMb,
      hfRepo: 'csukuangfj2/$id',
      files: [model, 'tokens.txt', 'voices.bin'],
    );

final _kittenNano = _kitten('kitten-nano-en-v0_8-int8', 'model.int8.onnx', 28);
final _kittenMini = _kitten('kitten-mini-en-v0_8', 'model.onnx', 82);

final voiceCatalog = <Voice>[
  Voice(
    id: 'alan',
    name: 'Alan',
    description: 'Calm British male. The steadiest voice tested, and the '
        'fastest: starts speaking almost instantly. 61 MB.',
    pack: _piper('en_GB-alan-medium'),
    noiseScale: 0.333,
    noiseScaleW: 0.4,
  ),
  const Voice(
    id: 'supertonic-m',
    name: 'Sam',
    description: 'Smooth American male, more natural sounding. Fast. '
        '145 MB (shared with Ava).',
    pack: _supertonic,
    speakerId: 7,
    steps: 5,
  ),
  const Voice(
    id: 'supertonic-f',
    name: 'Ava',
    description: 'Calm female, natural sounding. Fast. 145 MB (shared with Sam).',
    pack: _supertonic,
    speakerId: 3,
    steps: 5,
  ),
  Voice(
    id: 'norman',
    name: 'Norman',
    description: 'Even-toned American male. Very fast. 61 MB.',
    pack: _piper('en_US-norman-medium'),
    noiseScale: 0.333,
    noiseScaleW: 0.4,
  ),
  const Voice(
    id: 'michael',
    name: 'Michael',
    description: 'Expressive American male (Kokoro). Slow to start on most '
        'phones. 150 MB.',
    pack: _kokoro,
    speakerId: 16,
  ),
  Voice(
    id: 'telugu-padmavathi',
    name: 'Padmavathi (తెలుగు)',
    description: 'Telugu, India accent (IndicTTS). Reads Telugu text. 61 MB.',
    pack: _teluguPiper('padmavathi'),
    lang: 'te',
  ),
  Voice(
    id: 'telugu-maya',
    name: 'Maya (తెలుగు)',
    description: 'Telugu, India accent (IndicTTS). Reads Telugu text. 61 MB.',
    pack: _teluguPiper('maya'),
    lang: 'te',
  ),
  Voice(
    id: 'telugu-venkatesh',
    name: 'Venkatesh (తెలుగు)',
    description: 'Telugu, India accent (IndicTTS). Reads Telugu text. 61 MB.',
    pack: _teluguPiper('venkatesh'),
    lang: 'te',
  ),
  ...kittenVoices,
];


/// Kitten speakers are numbered, not named, in the model. The ids below were
/// picked by measuring the median pitch of the same passage on both Kitten
/// models (Windows run; same order on Nano and Mini): 2 is the lowest, 4 is
/// mid-low, 7 the highest. Gender is inferred from pitch only.
final kittenVoices = <Voice>[
  Voice(
    id: 'kitten-nano-finn',
    name: 'Finn',
    description: 'Low, deeper voice (Kitten Nano). Small and very fast. '
        '28 MB.',
    pack: _kittenNano,
    speakerId: 2,
    phoneChecked: false,
  ),
  Voice(
    id: 'kitten-nano-jude',
    name: 'Jude',
    description: 'Mid-low, relaxed voice (Kitten Nano). Small and very '
        'fast. 28 MB (shared with Finn and Wren).',
    pack: _kittenNano,
    speakerId: 4,
    phoneChecked: false,
  ),
  Voice(
    id: 'kitten-nano-wren',
    name: 'Wren',
    description: 'Higher, brighter voice (Kitten Nano). Small and very '
        'fast. 28 MB (shared with Finn and Jude).',
    pack: _kittenNano,
    speakerId: 7,
    phoneChecked: false,
  ),
  Voice(
    id: 'kitten-mini-finn',
    name: 'Finn (Mini)',
    description: 'The low voice from the larger Kitten Mini model: '
        'slower to speak, a little fuller. 82 MB.',
    pack: _kittenMini,
    speakerId: 2,
    phoneChecked: false,
  ),
];

/// The Pocket TTS model used by cloned voices. Not a voice itself (the model
/// has no default voice; it speaks in the voice of a reference clip), so it
/// is not in [voiceCatalog]. Files and sizes read from the live Hugging Face
/// repo on 2026-12-15; the repo's `test_wavs/` clips are deliberately not
/// downloaded. Weights are CC-BY-4.0 (attribution in Settings, Voice cloning).
const pocketPack = VoicePack(
  id: 'sherpa-onnx-pocket-tts-int8-2026-01-26',
  model: VoiceModel.pocket,
  sizeMb: 198,
  hfRepo: 'csukuangfj2/sherpa-onnx-pocket-tts-int8-2026-01-26',
  files: [
    'lm_flow.int8.onnx',
    'lm_main.int8.onnx',
    'encoder.onnx',
    'decoder.int8.onnx',
    'text_conditioner.onnx',
    'vocab.json',
    'token_scores.json',
  ],
);

const defaultVoiceId = 'alan';

Voice voiceById(String? id, {List<Voice> extra = const []}) => [
      ...voiceCatalog,
      ...extra,
    ].firstWhere((v) => v.id == id, orElse: () => voiceCatalog.first);
