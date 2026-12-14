// Measurement harness for cloned (Pocket) voice quality. Gated: runs only
// when CLONE_QUALITY=<output dir> is set and Pocket, Alan and Norman are in
// VOICE_TEST_DIR (default C:/Users/DELL/dev/test-assets). CLONE_ASR=<dir with
// Whisper tiny.en: tiny.en-{encoder,decoder}.int8.onnx + tiny.en-tokens.txt>
// adds a word-error-rate for every generated line (intelligibility through
// an independent recogniser, the nearest thing to listening this machine has).
//
// No third-party audio is used: references are made by Alan and Norman (Piper).
// Output: <dir>/results.jsonl (one line per generation) and the WAV files, for
// offline analysis. Pick an experiment with --plain-name, e.g.
//   flutter test test/clone_quality_test.dart --plain-name base
// It cannot judge whether a voice "sounds natural"; it measures.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audiobook/audio/audio_decode.dart';
import 'package:audiobook/audio/speech_check.dart';
import 'package:audiobook/audio/voice_sample.dart';
import 'package:audiobook/audio/wav.dart';
import 'package:audiobook/services/clone_service.dart';
import 'package:audiobook/tts/clone_guard.dart';
import 'package:audiobook/tts/clone_profiles.dart';
import 'package:audiobook/tts/tts_engine.dart';
import 'package:audiobook/tts/voice_catalog.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sherpa_onnx/sherpa_onnx.dart' as so;

const lines = <String>[
  'The rain had not stopped for three days.',
  'She walked slowly down the long corridor, listening to her own footsteps.',
  'Nobody answered when he called out, and the house stayed quiet.',
  'Later, the river rose over the road and the village waited.',
  'He ran.',
  'Why would anyone leave a lamp burning in an empty room?',
  '"I am not afraid of you," she said, though her voice shook.',
  'The old captain looked out across the grey water, remembering every storm that had ever tried to sink his ship, and every sailor who had not come home.',
  'By the time the sun came up, the fields were white with frost and the smoke of a hundred chimneys stood straight in the still air.',
  'Chapter three',
  'It was a quiet morning in the harbour town and the fishermen were already mending their nets along the stone quay while the gulls wheeled overhead and the bells began to ring.',
  'Two hundred and fifty miles from home, he finally stopped to rest.',
];

/// The extremes the reader can hand the model: one word fragments and the
/// longest unit the splitter allows (300 characters, lib/text/sentences.dart).
const extremes = <String>[
  'Yes.',
  'No.',
  'Oh, God.',
  '"Wait," he said.',
  'Mr. Hargrove, who had been waiting since nine, stood up and said that he had never in all his years been treated with such disregard.',
  'The road ran north along the river for a day and a half, then turned inland through the pine forests where the snow lay deep between the trunks, and where the only sound was the creak of the wagon wheels and the slow breathing of the tired horses, until at last they came out onto the high pasture.',
  'It had been, he thought as he watched the last of the light drain out of the western windows and the servants moved quietly through the hall with their tapers, the longest winter of his life, and not because of the cold, which he had borne before, but because of the waiting, which he had not.',
];

/// 1 to 6 word sentences, to find where the model becomes dependable.
const shortLines = <String>[
  'Stop.', 'Get out!', 'Not yet.', 'Come here.', 'I know.', 'Run!',
  'Get out of here!', 'Not like that.', 'I do not know.', 'She was gone.',
  'Where are you going?', 'It was too late.', 'He looked at her.',
  'Nobody moved at all.', 'The door was open.',
  'They waited for him to speak.', 'The lamp flickered and went out.',
  'She did not look back once.',
];

void main() {
  final out = Platform.environment['CLONE_QUALITY'];
  final root = Directory(Platform.environment['VOICE_TEST_DIR'] ??
      'C:/Users/DELL/dev/test-assets');
  final alan = voiceById('alan');
  final norman = voiceById('norman');
  final here = out != null &&
      Directory(p.join(root.path, pocketPack.id)).existsSync() &&
      Directory(p.join(root.path, alan.pack.id)).existsSync() &&
      Directory(p.join(root.path, norman.pack.id)).existsSync();
  final skip = here ? false : 'set CLONE_QUALITY and install Pocket/Alan/Norman';

  late so.OfflineTts tts;
  so.OfflineRecognizer? asr;
  late IOSink log;
  final refs = <String, ({Float32List x, int rate})>{};

  Future<({Float32List x, int rate})> record(Voice v) async {
    final e = await TtsEngine.start(await VoiceStore.at(root).locate(v));
    try {
      final parts = <Float32List>[];
      var rate = 0;
      for (final t in lines.take(4)) {
        final r = await e.synthesize(t);
        rate = r.sampleRate;
        parts
          ..add(r.samples)
          ..add(silence(const Duration(milliseconds: 250), rate));
      }
      return (x: concat(parts), rate: rate);
    } finally {
      e.dispose();
    }
  }

  Float32List addNoise(Float32List x, double snrDb, int seed) {
    final rnd = math.Random(seed);
    var e = 0.0;
    for (final v in x) {
      e += v * v;
    }
    final sigma = math.sqrt(e / x.length) / math.pow(10, snrDb / 20);
    return Float32List.fromList([
      for (final v in x)
        v +
            sigma *
                (rnd.nextDouble() + rnd.nextDouble() + rnd.nextDouble() - 1.5) *
                2
    ]);
  }

  setUpAll(() async {
    if (!here) return;
    final dir = p.join(Platform.environment['LOCALAPPDATA']!, 'Pub', 'Cache',
        'hosted', 'pub.dev', 'sherpa_onnx_windows-1.13.8', 'windows');
    DynamicLibrary.open(p.join(dir, 'onnxruntime.dll'));
    DynamicLibrary.open(p.join(dir, 'sherpa-onnx-c-api.dll'));
    so.initBindings();
    Directory(out).createSync(recursive: true);
    log = File(p.join(out, 'results.jsonl')).openWrite(mode: FileMode.append);

    final f = VoiceStore.at(root);
    final pk = (await f.locate(voiceById('alan'))); // for dir only
    expect(pk.model, VoiceModel.piper);
    final pocket = p.join(root.path, pocketPack.id);
    String at(String n) => p.join(pocket, n);
    tts = so.OfflineTts(so.OfflineTtsConfig(
      model: so.OfflineTtsModelConfig(
        pocket: so.OfflineTtsPocketModelConfig(
          lmFlow: at('lm_flow.int8.onnx'),
          lmMain: at('lm_main.int8.onnx'),
          encoder: at('encoder.onnx'),
          decoder: at('decoder.int8.onnx'),
          textConditioner: at('text_conditioner.onnx'),
          vocabJson: at('vocab.json'),
          tokenScoresJson: at('token_scores.json'),
        ),
        numThreads: 4,
        debug: false,
      ),
      maxNumSenetences: 1,
    ));

    final asrDir = Platform.environment['CLONE_ASR'];
    if (asrDir != null) {
      String a(String n) => p.join(asrDir, n);
      asr = so.OfflineRecognizer(so.OfflineRecognizerConfig(
        model: so.OfflineModelConfig(
          whisper: so.OfflineWhisperModelConfig(
              encoder: a('tiny.en-encoder.int8.onnx'),
              decoder: a('tiny.en-decoder.int8.onnx'),
              language: 'en',
              task: 'transcribe'),
          tokens: a('tiny.en-tokens.txt'),
          numThreads: 2,
        ),
      ));
    }

    for (final v in [alan, norman]) {
      final r = await record(v);
      refs['${v.id}-raw'] = r;
      final wav = encodeWav16(r.x, r.rate);
      final ins = inspectBytes(wav);
      expect(ins.blocked, isFalse, reason: '${ins.blockers}');
      refs['${v.id}-prod'] = (x: ins.prepared!.samples, rate: 24000);
      for (final dn in [true, false]) {
        refs['${v.id}-noisy15${dn ? '' : '-raw'}'] = (
          x: prepareForTest(addNoise(r.x, 15, 7), r.rate, denoise: dn),
          rate: 24000
        );
      }
    }
    // A real human recording (not committed; measurement input only).
    final human = Platform.environment['CLONE_HUMAN'];
    if (human != null) {
      final raw = decodeAudio(File(human).readAsBytesSync());
      final mono = raw.mono;
      refs['human-prod'] = (
        x: inspectBytes(File(human).readAsBytesSync()).prepared!.samples,
        rate: 24000
      );
      final seg = Float32List.sublistView(mono, 0, raw.sampleRate * 25);
      refs['human-prod-raw'] = (
        x: prepare(decodeAudio(File(human).readAsBytesSync()), denoise: false)
            .samples,
        rate: 24000
      );
      final tel = resample(resample(seg, raw.sampleRate, 8000), 8000, raw.sampleRate);
      final variants = {
        'noisy15': addNoise(seg, 15, 3),
        'noisy8': addNoise(seg, 8, 3),
        'reverb': reverb(seg, raw.sampleRate),
        '8k': tel,
      };
      for (final e in variants.entries) {
        for (final dn in [true, false]) {
          refs['human-${e.key}${dn ? '' : '-raw'}'] = (
            x: prepareForTest(e.value, raw.sampleRate, denoise: dn),
            rate: 24000
          );
        }
      }
      final prod = refs['human-prod']!.x;
      for (final sec in [4, 8, 12]) {
        refs['human-${sec}s'] =
            (x: Float32List.fromList(prod.sublist(0, 24000 * sec)), rate: 24000);
      }
    }
    File(p.join(out, 'ref_alan_prod.wav')).writeAsBytesSync(
        encodeWav16(refs['alan-prod']!.x, 24000));
    File(p.join(out, 'ref_alan_raw.wav')).writeAsBytesSync(
        encodeWav16(refs['alan-raw']!.x, refs['alan-raw']!.rate));
  });

  tearDownAll(() async {
    if (here) await log.flush();
    if (here) await log.close();
  });

  String? recognise(Float32List x, int rate) {
    final r = asr;
    if (r == null) return null;
    final s = r.createStream();
    s.acceptWaveform(samples: x, sampleRate: rate);
    r.decode(s);
    final t = r.getResult(s).text;
    s.free();
    return t;
  }

  /// One generation + all measurements, appended to results.jsonl.
  Map<String, Object?> run(String exp, String refKey, String text,
      {int steps = 5,
      int rep = 0,
      Map<String, Object> extra = const {},
      bool closed = true,
      int? refRate,
      Float32List? refOverride}) {
    final ref = refs[refKey]!;
    final spoken = closed ? closeSentence(text) : text;
    final w = Stopwatch()..start();
    final audio = tts.generateWithConfig(
      text: spoken,
      config: so.OfflineTtsGenerationConfig(
        numSteps: steps,
        referenceAudio: refOverride ?? ref.x,
        referenceSampleRate: refRate ?? ref.rate,
        extra: extra,
      ),
    );
    w.stop();
    final x = audio.samples;
    final m = measureSpeech(x, audio.sampleRate);
    final heard = recognise(x, audio.sampleRate);
    final row = <String, Object?>{
      'exp': exp,
      'ref': refKey,
      'steps': steps,
      'rep': rep,
      'closed': closed,
      'extra': extra,
      'text': text,
      'chars': text.length,
      'rate': audio.sampleRate,
      'sec': x.length / audio.sampleRate,
      'ms': w.elapsedMilliseconds,
      ...m.toJson(),
      if (heard != null) 'heard': heard,
      if (heard != null) 'wer': wordErrorRate(text, heard),
    };
    final name =
        '${exp}_${refKey}_s${steps}_${lines.indexOf(text) + extremes.indexOf(text) + shortLines.indexOf(text) + 2}_${extra.hashCode.abs() % 1000}_$rep.wav';
    File(p.join(out!, name)).writeAsBytesSync(encodeWav16(x, audio.sampleRate));
    row['file'] = name;
    log.writeln(jsonEncode(row));
    return row;
  }

  test('base: production settings, two voices, 3 repeats', () {
    for (final key in ['alan-prod', 'norman-prod']) {
      for (final t in lines) {
        for (var rep = 0; rep < 3; rep++) {
          final r = run('base', key, t, rep: rep);
          // ignore: avoid_print
          print('$key ${r['chars']}ch ${(r['sec'] as double).toStringAsFixed(1)}s '
              'wer=${r['wer']} flat=${r['flatness']} rep=${r['repeat']}');
        }
      }
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 30)));

  test('piper: recogniser baseline on the source voices', () async {
    for (final v in [alan, norman]) {
      final e = await TtsEngine.start(await VoiceStore.at(root).locate(v));
      try {
        for (final t in lines) {
          final r = await e.synthesize(t);
          final m = measureSpeech(r.samples, r.sampleRate);
          final heard = recognise(r.samples, r.sampleRate);
          final fname = 'piper_${v.id}_${lines.indexOf(t)}.wav';
          File(p.join(out!, fname)).writeAsBytesSync(
              encodeWav16(r.samples, r.sampleRate));
          log.writeln(jsonEncode({
            'exp': 'piper',
            'file': fname,
            'rep': 0,
            'ref': v.id,
            'text': t,
            'chars': t.length,
            'sec': r.audioSeconds,
            ...m.toJson(),
            'heard': heard,
            'wer': heard == null ? null : wordErrorRate(t, heard),
          }));
        }
      } finally {
        e.dispose();
      }
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 10)));

  test('human: real recording and its degraded copies', () {
    for (final key in refs.keys.where((k) =>
        k.startsWith('human') && !RegExp(r'\d+s$').hasMatch(k))) {
      for (final t in lines) {
        run('human', key, t);
      }
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 30)));

  test('extremes: one word fragments and 300 character units', () {
    for (final key in ['alan-prod', 'norman-prod']) {
      for (final t in extremes) {
        for (var rep = 0; rep < 4; rep++) {
          run('extremes', key, t, rep: rep);
        }
      }
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 30)));

  test('short: where short sentences stop being dependable', () {
    for (final key in ['alan-prod', 'norman-prod']) {
      for (final t in shortLines) {
        for (var rep = 0; rep < 5; rep++) {
          run('short', key, t, rep: rep);
        }
      }
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 30)));

  test('frames: does the native max_frames cap work', () {
    for (final mf in [20, 40, 80, 200, 0]) {
      final r = run('frames', 'alan-prod', lines[7],
          extra: mf == 0 ? const {} : {'max_frames': mf}, rep: mf);
      // ignore: avoid_print
      print('max_frames $mf -> ${(r['sec'] as double).toStringAsFixed(2)} s in ${r['ms']} ms');
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  test('piper-short: control for the one and two word lines', () async {
    final e = await TtsEngine.start(await VoiceStore.at(root).locate(alan));
    try {
      for (final t in ['No.', 'Oh, God.', 'Hello world.']) {
        var wrong = 0;
        for (var i = 0; i < 10; i++) {
          final r = await e.synthesize(t);
          final heard = recognise(r.samples, r.sampleRate);
          if (heard == null || wordErrorRate(t, heard) > 0.5) wrong++;
        }
        // ignore: avoid_print
        print('piper "$t": recogniser disagrees on $wrong of 10');
      }
    } finally {
      e.dispose();
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  test('engine: the apps own path (retry, frame cap) on the lines that ran away', () async {
    final tmp = Directory.systemTemp.createTempSync('cq');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final store = CloneProfileStore(Directory(p.join(tmp.path, 'c')));
    final prepared = PreparedSample(refs['alan-prod']!.x, 24000, 'abcdef123456');
    final profile = await store.create('Alan', prepared);
    final e = await TtsEngine.start(
        await VoiceStore.at(root).locate(store.voiceFor(profile)),
        numThreads: 4);
    addTearDown(e.dispose);
    for (final text in ['No.', 'Oh, God.', 'Yes.', 'Chapter three', 'Hello world']) {
      final secs = <double>[], ms = <int>[];
      var broken = 0;
      for (var i = 0; i < 25; i++) {
        final r = await e.synthesize(text);
        secs.add(r.audioSeconds);
        ms.add(r.elapsed.inMilliseconds);
        final heard = recognise(r.samples, r.sampleRate);
        if (heard == null || wordErrorRate(text, heard) > 0.5) broken++;
        log.writeln(jsonEncode({
          'exp': 'engine',
          'text': text,
          'chars': text.length,
          'sec': r.audioSeconds,
          'ms': r.elapsed.inMilliseconds,
          'heard': heard,
          'wer': heard == null ? null : wordErrorRate(text, heard),
        }));
      }
      secs.sort();
      ms.sort();
      // ignore: avoid_print
      print('"$text": 25 runs, seconds min ${secs.first.toStringAsFixed(2)} '
          'median ${secs[12].toStringAsFixed(2)} max ${secs.last.toStringAsFixed(2)}; '
          'work max ${ms.last} ms; recogniser disagrees on $broken');
      expect(secs.last, lessThan(frameCapSeconds(text) + 0.2), reason: text);
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 20)));

  test('steps: flow steps sweep', () {
    for (final s in [1, 2, 3, 8, 12]) {
      for (final t in lines) {
        run('steps', 'alan-prod', t, steps: s);
      }
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 30)));

  test('temp: temperature sweep', () {
    for (final tmp in [0.0, 0.3, 0.5, 0.7, 1.0]) {
      for (final t in lines) {
        run('temp', 'alan-prod', t, extra: {'temperature': tmp});
      }
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 30)));

  test('refs: reference variants', () {
    for (final key in ['alan-raw', 'alan-noisy15', 'alan-noisy15-raw']) {
      for (final t in lines) {
        run('refs', key, t);
      }
    }
    // the same clip with the rate label wrong by 22.05 vs 24 kHz
    for (final t in lines) {
      run('refs', 'alan-prod', t, refRate: 22050);
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 30)));

  test('unpunctuated: guard off vs on', () {
    for (final t in lines) {
      for (var rep = 0; rep < 2; rep++) {
        run('open', 'alan-prod', t, closed: false, rep: rep);
      }
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 30)));
}

/// A noisy recording through the same import path as a WAV file.
Float32List prepareForTest(Float32List x, int rate, {bool denoise = true}) {
  final audio = decodeAudio(encodeWav16(x, rate));
  return prepare(audio, denoise: denoise).samples;
}

/// Synthetic room: the signal convolved with an exponentially decaying noise
/// tail (about 0.5 s to -60 dB), mixed so reverb is about as loud as the
/// direct sound. Deterministic.
Float32List reverb(Float32List x, int rate) {
  final rnd = math.Random(11);
  final n = (rate * 0.5).round();
  final ir = Float64List(n);
  for (var i = 0; i < n; i++) {
    ir[i] = (rnd.nextDouble() * 2 - 1) * math.exp(-6.9 * i / n);
  }
  var norm = 0.0;
  for (final v in ir) {
    norm += v * v;
  }
  norm = math.sqrt(norm);
  final len = math.min(x.length, rate * 25);
  final y = Float32List(len);
  // decimated sparse convolution: every tap, but only the first 25 s
  for (var i = 0; i < len; i++) {
    var acc = 0.0;
    for (var k = 0; k < n && k <= i; k += 1) {
      acc += x[i - k] * ir[k];
    }
    y[i] = (x[i] + 1.0 * acc / norm).toDouble();
  }
  return y;
}
