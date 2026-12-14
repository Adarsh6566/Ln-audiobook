// Runs the real Michael voice on the PC. Needs the unpacked voice package in
// VOICE_TEST_DIR (default C:/Users/DELL/dev/test-assets); skipped otherwise.
import 'dart:ffi';
import 'dart:io';

import 'package:audiobook/bench/voice_benchmark.dart';
import 'package:audiobook/tts/tts_engine.dart';
import 'package:audiobook/tts/voice_catalog.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final root = Directory(Platform.environment['VOICE_TEST_DIR'] ??
      'C:/Users/DELL/dev/test-assets');
  final voice = voiceById('michael');
  final pack = voice.pack;
  final available = Directory(p.join(root.path, pack.id)).existsSync();
  final skip = available ? false : 'voice package not found in ${root.path}';

  setUpAll(() {
    if (!Platform.isWindows || !available) return;
    // Windows 11 ships an older onnxruntime.dll in System32 that wins the
    // DLL search. Loading the package's copies first pins the right ones for
    // the whole process (the TTS worker isolate included).
    final dir = p.join(Platform.environment['LOCALAPPDATA']!, 'Pub', 'Cache',
        'hosted', 'pub.dev', 'sherpa_onnx_windows-1.13.8', 'windows');
    DynamicLibrary.open(p.join(dir, 'onnxruntime.dll'));
    DynamicLibrary.open(p.join(dir, 'sherpa-onnx-c-api.dll'));
  });

  // Every catalog voice downloaded on this PC, using the English-only
  // pronunciation data that ships in the app (root/espeak-ng-data).
  for (final v in voiceCatalog) {
    final here = Directory(p.join(root.path, v.pack.id)).existsSync();
    test('catalog voice "${v.name}" loads and speaks quickly', () async {
      final files = await VoiceStore.at(root).locate(v);
      final engine = await TtsEngine.start(files, numThreads: 4);
      addTearDown(engine.dispose);
      final watch = Stopwatch()..start();
      final r = await engine.synthesize('The rain had not stopped for three days.');
      // ignore: avoid_print
      print('${v.name}: first sentence in ${watch.elapsedMilliseconds} ms, '
          '${r.audioSeconds.toStringAsFixed(1)} s of audio');
      expect(r.audioSeconds, inInclusiveRange(1.0, 6.0));
      expect(r.samples.any((s) => s.abs() > 0.05), isTrue);
    }, skip: here ? false : 'not downloaded on this PC',
        timeout: const Timeout(Duration(minutes: 2)));
  }

  // Telugu letters given to a voice without the Telugu dictionary used to
  // crash the whole process (a native segfault). The engine now answers with
  // silence, and keeps working.
  for (final v in voiceCatalog.where((v) => v.lang != 'te')) {
    final here = Directory(p.join(root.path, v.pack.id)).existsSync();
    test('"${v.name}" does not crash on Telugu text', () async {
      final files = await VoiceStore.at(root).locate(v);
      final engine = await TtsEngine.start(files, numThreads: 2);
      addTearDown(engine.dispose);
      final telugu = await engine.synthesize('నమస్కారం. ఇది తెలుగు పరీక్ష.');
      expect(telugu.samples.every((s) => s.abs() < 0.001), isTrue);
      expect(telugu.audioSeconds, lessThan(2));
      final english = await engine.synthesize('The rain had not stopped.');
      expect(english.samples.any((s) => s.abs() > 0.05), isTrue);
    }, skip: here ? false : 'not downloaded on this PC',
        timeout: const Timeout(Duration(minutes: 2)));
  }

  // Pocket is not in the catalog (see lib/tts/engines.dart): this re-checks
  // the verified-on-Windows result. It needs the int8 package from
  // csukuangfj2/sherpa-onnx-pocket-tts-int8-2026-01-26, including
  // test_wavs/bria.wav as the reference clip.
  const pocketId = 'sherpa-onnx-pocket-tts-int8-2026-01-26';
  final pocketHere = Directory(p.join(root.path, pocketId)).existsSync();
  test('Pocket speaks with a reference clip, and refuses without one',
      () async {
    const pack = VoicePack(id: pocketId, model: VoiceModel.pocket, sizeMb: 200);
    final store = VoiceStore.at(root);
    final withClip = await store.locate(const Voice(
        id: 'pocket', name: 'Pocket', description: '', pack: pack,
        referenceFile: 'bria.wav'));
    final engine = await TtsEngine.start(withClip, numThreads: 4,
        startTimeout: const Duration(minutes: 2));
    addTearDown(engine.dispose);
    final r = await engine.synthesize('The rain had not stopped for three days.');
    expect(r.sampleRate, 24000);
    expect(r.audioSeconds, inInclusiveRange(1.0, 8.0));
    expect(r.samples.any((s) => s.abs() > 0.05), isTrue);

    // No clip: sherpa-onnx logs "reference_sample_rate 0 is invalid" and
    // returns no audio.
    final plain = await store.locate(const Voice(
        id: 'pocket', name: 'Pocket', description: '', pack: pack));
    final bare = await TtsEngine.start(plain, numThreads: 2,
        startTimeout: const Duration(minutes: 2));
    addTearDown(bare.dispose);
    final none = await bare.synthesize('Hello there.');
    expect(none.samples, isEmpty);
  }, skip: pocketHere ? false : 'Pocket package not found in ${root.path}',
      timeout: const Timeout(Duration(minutes: 3)));

  test('only Telugu voices may speak Telugu text', () {
    expect(canSpeak('te', 'నమస్కారం'), isTrue);
    expect(canSpeak('te', 'Hello'), isTrue);
    expect(canSpeak('en', 'Hello'), isTrue);
    expect(canSpeak('en', 'He said 你好'), isTrue);
    expect(canSpeak('en', 'నమస్కారం'), isFalse);
    expect(canSpeak('en', 'Hello నమస్కారం world'), isFalse);
  });

  test('Michael voice loads and speaks', () async {
    final files = await VoiceStore.at(root).locate(voice);
    final engine = await TtsEngine.start(files, numThreads: 4);
    addTearDown(engine.dispose);

    expect(engine.sampleRate, 24000);
    final result =
        await engine.synthesize('Hello. This is Michael, reading a test.');
    // Roughly 2–4 seconds of speech, and not silence.
    expect(result.audioSeconds, inInclusiveRange(1.5, 6.0));
    expect(result.samples.any((s) => s.abs() > 0.05), isTrue);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('benchmark writes a listenable sample of the passage', () async {
    final files = await VoiceStore.at(root).locate(voice);
    final engine = await TtsEngine.start(files, numThreads: 4);
    addTearDown(engine.dispose);

    final out = File(p.join('build', 'voice_sample', 'michael_sample.wav'));
    await out.parent.create(recursive: true);
    final result = await runBenchmark(
        engine: engine, text: samplePassage, output: out, numThreads: 4);

    expect(result.sentences.length, greaterThan(10));
    expect(result.totalAudioSeconds, greaterThan(20));
    expect(out.lengthSync(), greaterThan(44 + 24000 * 2 * 20));
    // ignore: avoid_print
    print('PC RTF ${result.rtf.toStringAsFixed(2)} '
        '(${(1 / result.rtf).toStringAsFixed(1)}x real time), '
        'audio ${result.totalAudioSeconds.toStringAsFixed(1)}s, '
        'first sentence ${result.firstSentenceLatency.inMilliseconds}ms');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));
}
