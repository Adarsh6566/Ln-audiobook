/// Steady background noise reduction for a voice-cloning reference.
///
/// Measured (docs/voice-cloning.md): Pocket copies the acoustics of its
/// reference into everything it says. A reference with hiss at 15 dB SNR
/// made every cloned sentence 20 times more noise-like (spectral flatness
/// 0.001 → 0.024) and raised the word error rate; at 8 dB SNR, 50 times. A
/// phone recording is rarely quieter than that. The noise floor of a
/// recording is nearly constant, so it is estimated from the quietest frames
/// of each frequency and subtracted (spectral subtraction with a gain floor
/// and smoothing in time, so it leaves no "musical" artefacts).
///
/// Pure Dart. Only ever applied to the reference clip, never to narration.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'fft.dart';

const _n = 1024;
const _hop = 256;

/// [x] with its stationary noise reduced. Returns [x] unchanged when it is
/// too short to estimate noise from or has no measurable noise floor.
///
/// [strength] scales how much of the estimated noise is subtracted (1 = the
/// estimate; the floor of the gain keeps speech intact either way).
Float32List reduceNoise(Float32List x, {double strength = 1.5}) {
  if (x.length < _n * 8) return x;
  final frames = (x.length - _n) ~/ _hop + 1;
  final bins = _n ~/ 2 + 1;
  final win = Float64List.fromList([
    for (var i = 0; i < _n; i++) math.sqrt(0.5 - 0.5 * math.cos(2 * math.pi * i / _n))
  ]);

  final re = List<Float64List>.generate(frames, (_) => Float64List(_n));
  final im = List<Float64List>.generate(frames, (_) => Float64List(_n));
  final power = List<Float64List>.generate(frames, (_) => Float64List(bins));
  for (var f = 0; f < frames; f++) {
    for (var i = 0; i < _n; i++) {
      re[f][i] = x[f * _hop + i] * win[i];
    }
    fftInPlace(re[f], im[f]);
    for (var k = 0; k < bins; k++) {
      power[f][k] = re[f][k] * re[f][k] + im[f][k] * im[f][k];
    }
  }

  // Noise floor per bin: the 15th percentile of its power over time, then
  // smoothed across neighbouring bins. Speech is rarely present in the
  // quietest 15% of frames in any one bin.
  final noise = Float64List(bins);
  final col = Float64List(frames);
  for (var k = 0; k < bins; k++) {
    for (var f = 0; f < frames; f++) {
      col[f] = power[f][k];
    }
    final sorted = Float64List.fromList(col)..sort();
    // Noise power per bin is roughly exponentially distributed, so its 15th
    // percentile is 0.16 of its mean: scale back up (a little less, since
    // speech lifts the low percentiles of some bins).
    noise[k] = sorted[(frames * 0.15).floor()] * 5.0;
  }
  final smoothNoise = Float64List(bins);
  for (var k = 0; k < bins; k++) {
    var s = 0.0;
    var c = 0;
    for (var j = math.max(0, k - 3); j <= math.min(bins - 1, k + 3); j++) {
      s += noise[j];
      c++;
    }
    smoothNoise[k] = s / c;
  }

  // Gains: Wiener-like, floored at -14 dB, smoothed over time (fast up,
  // slower down) so a word's onset is never clipped.
  const floorGain = 0.2;
  final gain = List<Float64List>.generate(frames, (_) => Float64List(bins));
  for (var f = 0; f < frames; f++) {
    for (var k = 0; k < bins; k++) {
      final p = power[f][k] + 1e-20;
      final snr = math.max(0.0, p / (strength * smoothNoise[k] + 1e-20) - 1);
      var g = snr / (snr + 1);
      g = math.sqrt(g); // amplitude gain
      gain[f][k] = math.max(floorGain, g);
    }
  }
  for (var f = 1; f < frames; f++) {
    for (var k = 0; k < bins; k++) {
      final prev = gain[f - 1][k];
      // release: may not fall faster than 0.7 per frame
      if (gain[f][k] < prev * 0.7) gain[f][k] = prev * 0.7;
    }
  }
  for (var f = frames - 2; f >= 0; f--) {
    for (var k = 0; k < bins; k++) {
      // attack: also look ahead so the gain opens before an onset
      if (gain[f][k] < gain[f + 1][k] * 0.7) gain[f][k] = gain[f + 1][k] * 0.7;
    }
  }

  final out = Float64List(x.length);
  final norm = Float64List(x.length);
  for (var f = 0; f < frames; f++) {
    for (var k = 0; k < bins; k++) {
      final g = gain[f][k];
      re[f][k] *= g;
      im[f][k] *= g;
      if (k > 0 && k < bins - 1) {
        re[f][_n - k] = re[f][k];
        im[f][_n - k] = -im[f][k];
      }
    }
    // inverse FFT via conjugate trick
    for (var i = 0; i < _n; i++) {
      im[f][i] = -im[f][i];
    }
    fftInPlace(re[f], im[f]);
    for (var i = 0; i < _n; i++) {
      final v = re[f][i] / _n * win[i];
      out[f * _hop + i] += v;
      norm[f * _hop + i] += win[i] * win[i];
    }
  }
  final res = Float32List(x.length);
  for (var i = 0; i < x.length; i++) {
    res[i] = norm[i] > 1e-6 ? (out[i] / norm[i]) : x[i].toDouble();
  }
  return res;
}
