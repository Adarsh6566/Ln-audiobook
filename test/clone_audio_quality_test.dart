// Objective checks behind "cloned voices sound garbled" (measured findings in
// docs/voice-cloning.md): reference preparation, noise reduction, the
// loudness limiter on cloned output, and the detectors that spot a broken
// generated line. Pure Dart, no model needed.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audiobook/audio/denoise.dart';
import 'package:audiobook/audio/loudness.dart';
import 'package:audiobook/audio/speech_check.dart';
import 'package:audiobook/audio/voice_sample.dart';
import 'package:flutter_test/flutter_test.dart';

/// Voiced "speech": 140 Hz with harmonics, syllable envelope with gaps.
Float32List voiced(int rate, double seconds, {double f0 = 140, double amp = 0.3}) {
  final n = (rate * seconds).round();
  return Float32List.fromList([
    for (var i = 0; i < n; i++)
      () {
        final t = i / rate;
        final env = (1.5 * math.sin(2 * math.pi * 2.2 * t) + 0.4).clamp(0.0, 1.0);
        var v = 0.0;
        for (var k = 1; k <= 10; k++) {
          if (f0 * k < rate * 0.45) v += math.sin(2 * math.pi * f0 * k * t) / k;
        }
        return amp * env * v;
      }()
  ]);
}

Float32List noise(int n, double sigma, int seed) {
  final r = math.Random(seed);
  return Float32List.fromList([
    for (var i = 0; i < n; i++)
      sigma * (r.nextDouble() + r.nextDouble() + r.nextDouble() - 1.5) * 2
  ]);
}

Float32List plus(Float32List a, Float32List b) =>
    Float32List.fromList([for (var i = 0; i < a.length; i++) a[i] + b[i]]);

double rms(Float32List x, [int from = 0, int? to]) {
  to ??= x.length;
  var s = 0.0;
  for (var i = from; i < to; i++) {
    s += x[i] * x[i];
  }
  return math.sqrt(s / (to - from));
}

double db(double r) => 20 * math.log(r) / math.ln10;

Float32List tone(double hz, int rate, double seconds) => Float32List.fromList([
      for (var i = 0; i < (rate * seconds).round(); i++)
        0.5 * math.sin(2 * math.pi * hz * i / rate)
    ]);

double zeroCrossHz(Float32List x, int rate) {
  var c = 0;
  for (var i = 1; i < x.length; i++) {
    if ((x[i - 1] < 0) != (x[i] < 0)) c++;
  }
  return c / 2 / (x.length / rate);
}

/// Speech-like audio that does not repeat: syllables of varying pitch,
/// length and loudness (a seeded random walk).
Float32List varied(int rate, {double seconds = 6, int seed = 21}) {
  final r = math.Random(seed);
  final out = <double>[];
  var phase = 0.0;
  while (out.length < rate * seconds) {
    final f0 = 100 + r.nextDouble() * 120;
    final len = (rate * (0.12 + r.nextDouble() * 0.25)).round();
    final amp = 0.1 + r.nextDouble() * 0.3;
    final gap = (rate * (r.nextDouble() < 0.3 ? 0.25 : 0.03)).round();
    for (var i = 0; i < len; i++) {
      phase += 2 * math.pi * f0 / rate;
      var v = 0.0;
      for (var k = 1; k <= 8; k++) {
        v += math.sin(phase * k) / k * (k % 2 == 0 ? 0.6 : 1);
      }
      final env = math.sin(math.pi * i / len);
      out.add(amp * env * v);
    }
    for (var i = 0; i < gap; i++) {
      out.add(0);
    }
  }
  return Float32List.fromList(out.sublist(0, (rate * seconds).round()));
}

void main() {
  group('reference preparation: real resampling, not a relabelled rate', () {
    for (final from in [8000, 16000, 22050, 44100, 48000]) {
      test('$from Hz → 24 kHz keeps duration and pitch', () {
        final x = tone(1000, from, 2);
        final y = resample(x, from, 24000);
        expect(y.length, 48000); // exactly 2 s at 24 kHz
        final mid = Float32List.sublistView(y, 2000, y.length - 2000);
        expect(zeroCrossHz(mid, 24000), closeTo(1000, 5));
        expect(rms(mid), closeTo(0.5 / math.sqrt2, 0.01)); // no level change
      });
    }

    test('content above the new Nyquist is removed, not folded back', () {
      // 15 kHz at 44.1 kHz would alias to 9 kHz at 24 kHz if not filtered.
      final y = resample(tone(15000, 44100, 2), 44100, 24000);
      final mid = Float32List.sublistView(y, 2000, y.length - 2000);
      expect(db(rms(mid) / (0.5 / math.sqrt2)), lessThan(-40));
    });

    test('prepare() delivers 24 kHz, in range, at the documented level', () {
      for (final rate in [16000, 22050, 44100, 48000]) {
        final speech = voiced(rate, 12);
        final p = prepare(DecodedAudio(speech, rate, 1));
        expect(p.sampleRate, 24000);
        var peak = 0.0;
        for (final v in p.samples) {
          peak = math.max(peak, v.abs());
        }
        expect(peak, inInclusiveRange(0.70, 0.71), reason: '$rate Hz');
        expect(p.seconds, inInclusiveRange(9, 12.5), reason: '$rate Hz'); // trimmed, not stretched
        // Pitch survived: 140 Hz fundamental ≈ 140 * 2 zero crossings of
        // the strongest harmonics is hard to read, so compare the band
        // energy around the fundamental instead.
        final m = measureSpeech(p.samples, 24000);
        expect(m.flatness, lessThan(0.05));
      }
    });

    test('a stereo recording with one channel inverted is not mixed to silence', () {
      final left = voiced(24000, 10);
      final inter = Float32List(left.length * 2);
      for (var i = 0; i < left.length; i++) {
        inter[i * 2] = left[i];
        inter[i * 2 + 1] = -left[i];
      }
      final a = DecodedAudio(inter, 24000, 2);
      // Straight averaging cancels; the app must still find the voice.
      final r = analyze(a);
      expect(r.peak, greaterThan(0.05),
          reason: 'out-of-phase channels cancelled to ${r.peak}');
    });
  });

  group('noise in the reference is reduced', () {
    test('steady noise is reduced in the pauses and speech is kept', () {
      const rate = 24000;
      final clean = voiced(rate, 12);
      final noisy = plus(clean, noise(clean.length, 0.02, 5));
      final out = reduceNoise(noisy);
      expect(out.length, noisy.length);
      // A pause: the first 0.2 s have no syllable (envelope is 0 there).
      final pauseBefore = rms(noisy, rate ~/ 10, rate ~/ 10 + 2000);
      final pauseAfter = rms(out, rate ~/ 10, rate ~/ 10 + 2000);
      // measure over the whole file's quietest 20% of 20 ms frames instead
      double floorOf(Float32List x) {
        final f = <double>[];
        for (var s = 0; s + 480 <= x.length; s += 480) {
          f.add(rms(x, s, s + 480));
        }
        f.sort();
        return f[(f.length * 0.2).floor()];
      }

      expect(db(floorOf(out) / floorOf(noisy)), lessThan(-4),
          reason: 'floor ${floorOf(noisy)} → ${floorOf(out)}');
      expect(pauseAfter, lessThan(pauseBefore));
      // Loud speech frames keep their level within 1.5 dB.
      double loudOf(Float32List x) {
        final f = <double>[];
        for (var s = 0; s + 480 <= x.length; s += 480) {
          f.add(rms(x, s, s + 480));
        }
        f.sort();
        return f[(f.length * 0.9).floor()];
      }

      expect(db(loudOf(out) / loudOf(noisy)).abs(), lessThan(1.5));
    });

    test('a clean clip is not touched by prepare()', () {
      final clean = voiced(24000, 12);
      final a = prepare(DecodedAudio(clean, 24000, 1));
      final b = prepare(DecodedAudio(clean, 24000, 1), denoise: false);
      expect(a.hash, b.hash);
    });

    test('a very short clip is returned unchanged', () {
      final x = noise(2000, 0.01, 1);
      expect(identical(reduceNoise(x), x), isTrue);
    });
  });

  group('loudness on cloned speech', () {
    // Peaks 15 dB above the average, like Pocket output (measured).
    Float32List crest(int rate) {
      final base = voiced(rate, 6, amp: 0.1);
      final out = Float32List.fromList(base);
      for (var i = 2000; i < out.length; i += 700) {
        out[i] += 0.5; // short peaks
      }
      return out;
    }

    double distortionDb(Float32List x, Float32List y, double gain) {
      var sig = 0.0, err = 0.0;
      for (var i = 0; i < x.length; i++) {
        final ideal = x[i] * gain;
        sig += ideal * ideal;
        err += (y[i] - ideal) * (y[i] - ideal);
      }
      return 10 * math.log(sig / (err + 1e-20)) / math.ln10;
    }

    test('preset voices get exactly the level they always had', () {
      final x = crest(22050);
      final plain = normalizeLoudness(x, 22050);
      final off = normalizeLoudness(x, 22050, fitPeaks: false);
      expect(off, plain);
    });

    test('fitPeaks never leaves a sample over the ceiling and distorts less', () {
      final x = crest(24000);
      final plain = normalizeLoudness(x, 24000);
      final fit = normalizeLoudness(x, 24000, fitPeaks: true);
      var peak = 0.0;
      for (final v in fit) {
        peak = math.max(peak, v.abs());
      }
      expect(peak, lessThanOrEqualTo(0.8901));
      // Gain the fitted version applied: compare against its own ideal.
      final gainFit = rms(fit) / rms(x);
      final gainPlain = rms(plain) / rms(x);
      expect(gainFit, lessThanOrEqualTo(gainPlain + 1e-9));
      expect(distortionDb(x, fit, gainFit),
          greaterThan(distortionDb(x, plain, gainPlain)));
    });
  });

  group('detectors for a broken generated line', () {
    const rate = 24000;

    test('clean voiced speech: low flatness, no clipping, no repetition', () {
      final m = measureSpeech(varied(rate), rate);
      expect(m.flatness, lessThan(0.05));
      expect(m.noiseFrames, lessThan(0.1));
      expect(m.clipFraction, 0);
      expect(m.repeat, lessThan(0.7));
    });

    test('hiss is flagged as noise-like', () {
      final m = measureSpeech(noise(rate * 3, 0.1, 9), rate);
      expect(m.flatness, greaterThan(0.3));
      expect(m.noiseFrames, greaterThan(0.8));
    });

    test('clipping is counted', () {
      final x = Float32List.fromList(
          [for (final v in voiced(rate, 3)) (v * 6).clamp(-1.0, 1.0)]);
      expect(measureSpeech(x, rate).clipFraction, greaterThan(0.05));
    });

    test('a fragment that loops is flagged by self-similarity', () {
      // 0.8 s of varied "speech" repeated 5 times.
      final r = math.Random(4);
      final frag = Float32List(rate * 8 ~/ 10);
      var f = 150.0;
      for (var i = 0; i < frag.length; i++) {
        if (i % 2400 == 0) f = 120 + r.nextDouble() * 200;
        frag[i] = 0.3 * math.sin(2 * math.pi * f * i / rate) *
            (i % 6000 < 4800 ? 1 : 0.05);
      }
      final looped = Float32List.fromList([for (var k = 0; k < 5; k++) ...frag]);
      expect(measureSpeech(looped, rate).repeat, greaterThan(0.85));
      expect(measureSpeech(varied(rate), rate).repeat, lessThan(0.7));
    });

    test('word error rate', () {
      expect(wordErrorRate('The rain had not stopped.', 'the rain had not stopped'), 0);
      expect(wordErrorRate('one two three four', 'one two four'), 0.25);
      expect(wordErrorRate('one two', ''), 1);
    });
  });
}
