// Real cloning on this PC, from a clip the test makes itself: Alan (Piper)
// reads a paragraph, that becomes the recording, and Pocket then speaks in
// its voice. Needs the Pocket package and Alan in VOICE_TEST_DIR (default
// C:/Users/DELL/dev/test-assets); skipped otherwise. No third-party clip is
// used. Whether the clone *sounds like* the source is a listening judgement
// this test cannot make: it checks that cloning runs, that the reference is
// really used, and that the runaway guard holds.
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:audiobook/audio/wav.dart';
import 'package:audiobook/services/clone_service.dart';
import 'package:audiobook/tts/clone_guard.dart';
import 'package:audiobook/tts/clone_profiles.dart';
import 'package:audiobook/tts/tts_engine.dart';
import 'package:audiobook/tts/voice_catalog.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final root = Directory(Platform.environment['VOICE_TEST_DIR'] ??
      'C:/Users/DELL/dev/test-assets');
  final alan = voiceById('alan');
  final norman = voiceById('norman');
  final here = Directory(p.join(root.path, pocketPack.id)).existsSync() &&
      Directory(p.join(root.path, alan.pack.id)).existsSync() &&
      Directory(p.join(root.path, norman.pack.id)).existsSync();

  setUpAll(() {
    if (!Platform.isWindows || !here) return;
    // Windows 11's older System32 onnxruntime.dll would win otherwise.
    final dir = p.join(Platform.environment['LOCALAPPDATA']!, 'Pub', 'Cache',
        'hosted', 'pub.dev', 'sherpa_onnx_windows-1.13.8', 'windows');
    DynamicLibrary.open(p.join(dir, 'onnxruntime.dll'));
    DynamicLibrary.open(p.join(dir, 'sherpa-onnx-c-api.dll'));
  });

  Future<Uint8List> recordingBy(Voice v) async {
    final e = await TtsEngine.start(await VoiceStore.at(root).locate(v),
        numThreads: 4);
    try {
      const text = [
        'The rain had not stopped for three days.',
        'She walked slowly down the long corridor, listening to her own footsteps.',
        'Nobody answered when he called out, and the house stayed quiet.',
        'Later, the river rose over the road and the village waited.',
      ];
      final parts = <Float32List>[];
      var rate = 0;
      for (final t in text) {
        final r = await e.synthesize(t);
        rate = r.sampleRate;
        parts..add(r.samples)..add(silence(const Duration(milliseconds: 250), rate));
      }
      final tmp = File(p.join(Directory.systemTemp.createTempSync('rec').path, 'r.wav'));
      await writeWav(tmp, concat(parts), rate);
      return await tmp.readAsBytes();
    } finally {
      e.dispose();
    }
  }

  test('cloning runs from a imported recording and uses the reference',
      () async {
    final tmp = Directory.systemTemp.createTempSync('clone_synth');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final store = CloneProfileStore(Directory(p.join(tmp.path, 'c')));

    final profiles = <CloneProfile>[];
    for (final source in [alan, norman]) {
      final inspected = inspectBytes(await recordingBy(source));
      expect(inspected.blocked, isFalse, reason: '${inspected.blockers}');
      profiles.add(await store.create(source.name, inspected.prepared!));
    }

    final spoken = <String, Float32List>{};
    for (final profile in profiles) {
      final voice = store.voiceFor(profile);
      final files = await VoiceStore.at(root).locate(voice);
      final watch = Stopwatch()..start();
      final engine = await TtsEngine.start(files,
          numThreads: 4, startTimeout: const Duration(minutes: 2));
      addTearDown(engine.dispose);
      // ignore: avoid_print
      print('${profile.name}: load ${watch.elapsedMilliseconds} ms');
      expect(engine.sampleRate, 24000);

      for (final text in [
        'The rain had not stopped for three days.',
        'He ran. She ran. They all ran, and the dogs ran after them, barking '
            'at nothing in particular, until the road ended at the river.',
      ]) {
        final r = await engine.synthesize(text);
        // ignore: avoid_print
        print('${profile.name}: ${r.audioSeconds.toStringAsFixed(1)} s of audio '
            'in ${r.elapsed.inMilliseconds} ms');
        expect(r.audioSeconds, inInclusiveRange(1.5, maxPlausibleSeconds(text)));
        expect(r.samples.any((s) => s.abs() > 0.05), isTrue);
        expect(r.elapsed.inMilliseconds / 1000 / r.audioSeconds, lessThan(1.5),
            reason: 'faster than real time on this PC');
        spoken.putIfAbsent(profile.id, () => r.samples);
      }

      // Unpunctuated lines used to run on for up to 38 s (see
      // clone_guard.dart); the guard must keep every one short.
      for (var i = 0; i < 4; i++) {
        final r = await engine.synthesize('Hello world');
        expect(r.audioSeconds, lessThan(maxPlausibleSeconds('Hello world.')),
            reason: 'run $i');
      }
      engine.dispose();
    }

    // Two different recordings must not give the same audio.
    final a = spoken[profiles[0].id]!, b = spoken[profiles[1].id]!;
    var same = a.length == b.length;
    if (same) {
      for (var i = 0; i < a.length && same; i++) {
        same = (a[i] - b[i]).abs() < 1e-4;
      }
    }
    expect(same, isFalse, reason: 'the reference clip must change the voice');
  }, skip: here ? false : 'Pocket, Alan and Norman packages not in ${root.path}',
      timeout: const Timeout(Duration(minutes: 6)));
}
