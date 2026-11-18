// Compares candidate voices on the PC: load time, time to first sentence,
// real-time factor, and a WAV of each reading the same passage (for pitch
// analysis by tool/pitch_report.py). Run with AUDITION=1; skipped otherwise.
import 'dart:ffi';
import 'dart:io';

import 'package:audiobook/bench/voice_benchmark.dart';
import 'package:audiobook/tts/tts_engine.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _narration = '''The rain had not stopped for three days, and the lanterns along Willow Street burned a sickly green.
Mira pulled her hood lower and pushed open the door of the shop. The old man behind the counter did not look up from his ledger.
She set the package down and waited. For a long moment neither of them spoke, and the only sound was the rain against the glass.
By midnight, the package was gone, and so was the shop.''';

VoicePack _pack(String id, VoiceModel m) => VoicePack(id: id, model: m, sizeMb: 0);

final _candidates = <Voice>[
  for (final (name, sid) in [
    ('michael', 16), ('onyx', 17), ('echo', 12), ('eric', 13), ('liam', 15),
    ('george', 26), ('lewis', 27), ('daniel', 24), ('fable', 25),
    ('nicole', 6), ('heart', 3), ('sky', 10), ('emma', 21),
  ])
    Voice(
        id: 'kokoro-$name',
        name: name,
        description: '',
        pack: _pack('kokoro-int8-multi-lang-v1_0', VoiceModel.kokoro),
        speakerId: sid),
  for (var sid = 0; sid < 10; sid++)
    Voice(
        id: 'supertonic-$sid',
        name: 'supertonic $sid',
        description: '',
        pack: _pack('supertonic-3', VoiceModel.supertonic),
        speakerId: sid),
  for (var sid = 0; sid < 8; sid++)
    Voice(
        id: 'kitten-mini-$sid',
        name: 'kitten mini $sid',
        description: '',
        pack: _pack('kitten-mini-en-v0_8', VoiceModel.kitten),
        speakerId: sid),
  for (final sid in [0, 2, 4, 6])
    Voice(
        id: 'kitten-nano-$sid',
        name: 'kitten nano $sid',
        description: '',
        pack: _pack('kitten-nano-en-v0_8-int8', VoiceModel.kitten),
        speakerId: sid),
  for (final v in ['en_US-ryan-medium', 'en_US-norman-medium', 'en_GB-alan-medium',
      'en_US-lessac-medium', 'en_US-hfc_male-medium']) ...[
    Voice(
        id: 'piper-$v',
        name: v,
        description: '',
        pack: _pack('vits-piper-$v', VoiceModel.piper)),
    Voice(
        id: 'piper-$v-steady',
        name: '$v steady',
        description: '',
        pack: _pack('vits-piper-$v', VoiceModel.piper),
        noiseScale: 0.333,
        noiseScaleW: 0.4),
  ],
];

void main() {
  final root = Directory(Platform.environment['VOICE_TEST_DIR'] ??
      'C:/Users/DELL/dev/test-assets');
  final enabled = Platform.environment['AUDITION'] == '1';
  final only = Platform.environment['AUDITION_ONLY'];

  setUpAll(() {
    if (!Platform.isWindows || !enabled) return;
    final dir = p.join(Platform.environment['LOCALAPPDATA']!, 'Pub', 'Cache',
        'hosted', 'pub.dev', 'sherpa_onnx_windows-1.13.8', 'windows');
    DynamicLibrary.open(p.join(dir, 'onnxruntime.dll'));
    DynamicLibrary.open(p.join(dir, 'sherpa-onnx-c-api.dll'));
  });

  test('audition', () async {
    final store = VoiceStore.at(root);
    final out = Directory(p.join('build', 'audition'))..createSync(recursive: true);
    final report = StringBuffer('voice\tload_ms\tfirst_ms\trtf\taudio_s\n');
    for (final voice in _candidates) {
      if (only != null && !voice.id.contains(only)) continue;
      if (!Directory(p.join(root.path, voice.pack.id)).existsSync()) {
        report.writeln('${voice.id}\tMISSING');
        continue;
      }
      try {
        final watch = Stopwatch()..start();
        final engine =
            await TtsEngine.start(await store.locate(voice), numThreads: 4);
        final load = watch.elapsedMilliseconds;
        final result = await runBenchmark(
            engine: engine,
            text: _narration,
            output: File(p.join(out.path, '${voice.id}.wav')),
            numThreads: 4);
        engine.dispose();
        report.writeln('${voice.id}\t$load\t'
            '${result.firstSentenceLatency.inMilliseconds}\t'
            '${result.rtf.toStringAsFixed(3)}\t'
            '${result.totalAudioSeconds.toStringAsFixed(1)}');
      } catch (e) {
        report.writeln('${voice.id}\tERROR $e');
      }
    }
    File(p.join(out.path, 'timings.tsv')).writeAsStringSync(report.toString());
    // ignore: avoid_print
    print(report);
  }, skip: enabled ? false : 'set AUDITION=1', timeout: const Timeout(Duration(minutes: 40)));
}
