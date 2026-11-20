/// Phase 0 measurement: read a passage the way the real player will
/// (sentence by sentence, with pauses) and record how fast the phone does it.
/// The numbers decide whether audio can be generated live or must be
/// prepared ahead of time.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';

import '../audio/loudness.dart';
import '../audio/wav.dart';
import '../reader/utterances.dart'
    show paragraphPause, sceneBreakPause, sentencePause;
import '../text/sentences.dart';
import '../tts/tts_engine.dart';

class SentenceTiming {
  final int chars;
  final Duration generation;
  final double audioSeconds;

  const SentenceTiming(this.chars, this.generation, this.audioSeconds);

  double get rtf => generation.inMicroseconds / 1e6 / audioSeconds;
}

class BenchmarkResult {
  final File wav;
  final List<SentenceTiming> sentences;
  final Duration firstSentenceLatency;
  final double totalAudioSeconds;
  final int numThreads;

  const BenchmarkResult({
    required this.wav,
    required this.sentences,
    required this.firstSentenceLatency,
    required this.totalAudioSeconds,
    required this.numThreads,
  });

  Duration get totalGeneration =>
      sentences.fold(Duration.zero, (sum, s) => sum + s.generation);

  /// Real-time factor: generation time ÷ speech time. Below 1.0 means the
  /// phone speaks faster than it needs to, so live playback never stalls.
  double get rtf =>
      totalGeneration.inMicroseconds / 1e6 /
      sentences.fold(0.0, (sum, s) => sum + s.audioSeconds);

  SentenceTiming get slowest =>
      sentences.reduce((a, b) => a.rtf >= b.rtf ? a : b);
}

typedef BenchmarkProgress = void Function(int done, int total);

/// Called with each sentence's audio file as soon as it is generated, so a
/// caller can start playing before the rest is ready.
typedef SentenceReady = Future<void> Function(File sentenceWav);

Future<BenchmarkResult> runBenchmark({
  required TtsEngine engine,
  required String text,
  required File output,
  required int numThreads,
  BenchmarkProgress? onProgress,
  SentenceReady? onSentence,
}) async {
  final paragraphs = splitIntoParagraphs(text);
  final units = speechUnits(paragraphs);
  final total = units.length;
  final rate = engine.sampleRate;
  final parts = <Float32List>[];
  final timings = <SentenceTiming>[];
  final started = Stopwatch()..start();
  Duration? firstLatency;

  for (final unit in units) {
    final result = await engine.synthesize(unit.text);
    firstLatency ??= started.elapsed;
    final timing =
        SentenceTiming(unit.text.length, result.elapsed, result.audioSeconds);
    timings.add(timing);
    debugPrint('[bench] threads=$numThreads s=${timings.length}/$total '
        'chars=${timing.chars} gen=${timing.generation.inMilliseconds}ms '
        'audio=${timing.audioSeconds.toStringAsFixed(2)}s '
        'rtf=${timing.rtf.toStringAsFixed(2)}');
    onProgress?.call(timings.length, total);

    final (pi, si) = unit.sentences.last;
    final last = si == paragraphs[pi].sentences.length - 1;
    final sceneBreak = last &&
        pi + 1 < paragraphs.length &&
        paragraphs[pi + 1].isSceneBreak;
    final pause = silence(
        sceneBreak ? sceneBreakPause : last ? paragraphPause : sentencePause, rate);
    final speech = normalizeLoudness(result.samples, rate);
    parts
      ..add(speech)
      ..add(pause);
    if (onSentence != null) {
      final file = File('${output.path}.${timings.length}.wav');
      await writeWav(file, concat([speech, pause]), rate);
      await onSentence(file);
    }
  }

  final audio = concat(parts);
  await writeWav(output, audio, rate);
  // Per-sentence files were only a vehicle for live playback; the merged
  // file above is the keepsake. Never leave the temps behind in tmp/.
  for (var i = 1; i <= timings.length; i++) {
    final part = File('${output.path}.$i.wav');
    try {
      if (await part.exists()) await part.delete();
    } catch (_) {
      // Best effort: a leftover temp WAV is harmless.
    }
  }
  final result = BenchmarkResult(
    wav: output,
    sentences: timings,
    firstSentenceLatency: firstLatency ?? Duration.zero,
    totalAudioSeconds: audio.length / rate,
    numThreads: numThreads,
  );
  debugPrint('[bench] DONE threads=$numThreads sentences=${timings.length} '
      'audio=${result.totalAudioSeconds.toStringAsFixed(1)}s '
      'gen=${result.totalGeneration.inMilliseconds}ms '
      'rtf=${result.rtf.toStringAsFixed(2)} '
      'first=${result.firstSentenceLatency.inMilliseconds}ms '
      'slowest_rtf=${result.slowest.rtf.toStringAsFixed(2)}');
  return result;
}

/// Original sample in web-novel style: dialogue, an abbreviation, an em dash,
/// a number and a scene break — the things that trip narrators up.
const samplePassage = '''The rain had not stopped for three days, and the lanterns along Willow Street burned a sickly green.
Mira pulled her hood lower and pushed open the door of No. 17. "You're late," said the old man behind the counter. He did not look up from his ledger.
"I was followed." She set the package down. "Two of them. They wore the Guild's colors."
Dr. Harlan finally raised his eyes. For a long moment he said nothing at all. Then he laughed — a dry, tired sound, like pages turning.
"Then you were not followed, child. You were escorted."
* * *
By midnight, the package was gone, and so was the shop.''';
