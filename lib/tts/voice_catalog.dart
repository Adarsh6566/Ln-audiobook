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
];

const defaultVoiceId = 'alan';

Voice voiceById(String? id, {List<Voice> extra = const []}) => [
      ...voiceCatalog,
      ...extra,
    ].firstWhere((v) => v.id == id, orElse: () => voiceCatalog.first);
