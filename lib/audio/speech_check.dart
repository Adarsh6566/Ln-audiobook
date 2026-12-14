/// Objective checks on generated speech, so a garbled voice is caught by a
/// number instead of by someone listening. Pure Dart, no Flutter or IO.
///
/// None of these says a voice sounds *good*; they say when it is broken in
/// ways a spectrum can show: clipped, buzzing/noise-like (high spectral
/// flatness), looping on a fragment (self-similarity at some lag), mostly
/// silence, or the wrong length for its text. docs/voice-cloning.md lists
/// what they measured on real Pocket output and where the thresholds came
/// from.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'fft.dart';

const _fft = 512;
const _bands = 24;

class SpeechMetrics {
  final double seconds;
  final double peak;

  /// Share of samples at or beyond 0.999 of full scale.
  final double clipFraction;

  /// Average level of the speech frames in dBFS.
  final double rmsDb;

  /// Median spectral flatness (geometric/arithmetic mean of the power
  /// spectrum, 100 Hz to 8 kHz) of the speech frames: 0 = pure tones,
  /// 1 = white noise. Clean speech sits well below 0.2.
  final double flatness;

  /// Share of speech frames that are noise-like (flatness above 0.5);
  /// voiceless consonants make a few, a garbled voice makes many.
  final double noiseFrames;

  /// Highest mean cosine similarity between the band-energy pattern of
  /// the audio and itself shifted by 0.3 to 3 s: close to 1 means a
  /// fragment repeats. Ordinary speech stays well below.
  final double repeat;

  /// Longest run of near-silence inside the speech, in seconds.
  final double longestGap;

  /// Share of the time that is speech.
  final double speechShare;

  const SpeechMetrics(this.seconds, this.peak, this.clipFraction, this.rmsDb,
      this.flatness, this.noiseFrames, this.repeat, this.longestGap,
      this.speechShare);

  Map<String, Object> toJson() => {
        'peak': _r(peak),
        'clip': _r(clipFraction, 5),
        'rmsDb': _r(rmsDb, 1),
        'flatness': _r(flatness),
        'noiseFrames': _r(noiseFrames),
        'repeat': _r(repeat),
        'gap': _r(longestGap),
        'speechShare': _r(speechShare),
      };
}

double _r(double v, [int d = 3]) => double.parse(v.toStringAsFixed(d));

SpeechMetrics measureSpeech(Float32List x, int sampleRate) {
  final seconds = x.length / sampleRate;
  var peak = 0.0;
  var clipped = 0;
  for (final v in x) {
    final a = v.abs();
    if (a > peak) peak = a;
    if (a >= 0.999) clipped++;
  }
  final hop = math.max(1, (sampleRate * 0.01).round());
  final win = _fft;
  if (x.length < win * 2) {
    return SpeechMetrics(seconds, peak, 0, -120, 0, 0, 0, 0, 0);
  }
  final n = (x.length - win) ~/ hop + 1;
  final hann = Float64List.fromList([
    for (var i = 0; i < win; i++) 0.5 - 0.5 * math.cos(2 * math.pi * i / win)
  ]);
  final re = Float64List(win), im = Float64List(win);
  final frameDb = Float64List(n);
  final flat = Float64List(n);
  final feats = List<Float64List>.generate(n, (_) => Float64List(_bands));

  // Bands: geometric between 100 Hz and 0.45 of the rate.
  final hi = sampleRate * 0.45, lo = 100.0;
  final binHz = sampleRate / win;
  final flo = (100 / binHz).ceil(), fhi = (8000 / binHz).floor();

  for (var f = 0; f < n; f++) {
    var e = 0.0;
    for (var i = 0; i < win; i++) {
      final v = x[f * hop + i];
      e += v * v;
      re[i] = v * hann[i];
      im[i] = 0;
    }
    frameDb[f] = 10 * math.log(e / win + 1e-12) / math.ln10;
    fftInPlace(re, im);
    var lg = 0.0, am = 0.0;
    var cnt = 0;
    final bandSum = Float64List(_bands);
    final bandCnt = Int32List(_bands);
    for (var k = 1; k < win ~/ 2; k++) {
      final pw = re[k] * re[k] + im[k] * im[k] + 1e-12;
      if (k >= flo && k <= fhi) {
        lg += math.log(pw);
        am += pw;
        cnt++;
      }
      final hz = k * binHz;
      if (hz < lo || hz >= hi) continue;
      var b = (math.log(hz / lo) / math.log(hi / lo) * _bands).floor();
      if (b >= _bands) b = _bands - 1;
      bandSum[b] += pw;
      bandCnt[b]++;
    }
    flat[f] = cnt == 0 ? 0 : math.exp(lg / cnt) / (am / cnt);
    for (var b = 0; b < _bands; b++) {
      feats[f][b] = math.log(bandSum[b] / math.max(1, bandCnt[b]) + 1e-10);
    }
  }

  var maxDb = -200.0;
  for (final d in frameDb) {
    if (d > maxDb) maxDb = d;
  }
  // Speech = within 30 dB of the loudest frame.
  final isSpeech = [for (final d in frameDb) d > maxDb - 30];
  final speechIdx = [
    for (var i = 0; i < n; i++)
      if (isSpeech[i]) i
  ];
  if (speechIdx.isEmpty) {
    return SpeechMetrics(seconds, peak, clipped / x.length, -120, 0, 0, 0, 0, 0);
  }
  final flats = [for (final i in speechIdx) flat[i]]..sort();
  final medianFlat = flats[flats.length ~/ 2];
  final noisy = flats.where((v) => v > 0.5).length / flats.length;
  var sumE = 0.0;
  for (final i in speechIdx) {
    sumE += math.pow(10, frameDb[i] / 10);
  }
  final rmsDb = 10 * math.log(sumE / speechIdx.length) / math.ln10;

  // Longest silence between the first and last speech frame.
  var gap = 0, longest = 0;
  for (var i = speechIdx.first; i <= speechIdx.last; i++) {
    if (isSpeech[i]) {
      gap = 0;
    } else {
      gap++;
      if (gap > longest) longest = gap;
    }
  }

  // Self-similarity of the band pattern at lags 0.3 .. 3 s.
  final mean = Float64List(_bands);
  for (final i in speechIdx) {
    for (var b = 0; b < _bands; b++) {
      mean[b] += feats[i][b] / speechIdx.length;
    }
  }
  final unit = List<Float64List>.generate(n, (i) {
    final v = Float64List(_bands);
    var nn = 0.0;
    for (var b = 0; b < _bands; b++) {
      v[b] = feats[i][b] - mean[b];
      nn += v[b] * v[b];
    }
    nn = math.sqrt(nn);
    if (nn > 0) {
      for (var b = 0; b < _bands; b++) {
        v[b] /= nn;
      }
    }
    return v;
  });
  var best = 0.0;
  final minLag = (0.3 / 0.01).round(), maxLag = (3.0 / 0.01).round();
  for (var lag = minLag; lag <= maxLag && lag < n - 30; lag++) {
    var s = 0.0;
    var c = 0;
    for (var i = 0; i + lag < n; i++) {
      if (!isSpeech[i] || !isSpeech[i + lag]) continue;
      var d = 0.0;
      for (var b = 0; b < _bands; b++) {
        d += unit[i][b] * unit[i + lag][b];
      }
      s += d;
      c++;
    }
    // Need a good stretch of overlap, or a short tail would score high.
    if (c >= 40) best = math.max(best, s / c);
  }

  return SpeechMetrics(
      seconds,
      peak,
      clipped / x.length,
      rmsDb,
      medianFlat,
      noisy,
      best,
      longest * 0.01,
      speechIdx.length / n);
}

List<String> _words(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r"[^a-z0-9' ]"), ' ')
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .toList();

/// Word error rate of [heard] against [expected] (edit distance over words
/// divided by the number of expected words; can exceed 1).
double wordErrorRate(String expected, String heard) {
  final a = _words(expected), b = _words(heard);
  if (a.isEmpty) return b.isEmpty ? 0 : 1;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      cur[j] = math.min(
          math.min(cur[j - 1] + 1, prev[j] + 1),
          prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return prev[b.length] / a.length;
}
