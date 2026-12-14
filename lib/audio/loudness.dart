/// Makes speech loud enough to hear on a phone. Most voices come out of the
/// model quiet — around -24 dB average with peaks far below full scale — so
/// even at full phone volume they were hard to hear. Each sentence is
/// brought to the same speaking level and its peaks are held just under
/// full scale, the way spoken-word audio is mastered, so it is loud
/// without distorting.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Average level speech is brought to, in dB below full scale.
const speechLevelDb = -12.0;

/// No sample goes above this (-1 dB).
const _ceiling = 0.89;

/// Returns [samples] at [targetDb] average level with peaks limited.
///
/// With [fitPeaks] the gain is also held to what keeps the loudest 0.1% of
/// samples under the ceiling, so the limiter only trims stray peaks instead
/// of working on every syllable. Measured on cloned (Pocket) speech, whose
/// peaks stand 15 dB over its average: the plain target needed +10 dB of
/// gain and limited 11% to 21% of the samples by up to 9 dB, which leaves
/// the limited speech only 13 to 18 dB above its own distortion; fitting the
/// peaks gave 26 to 28 dB for a level 2 to 3 dB lower. Off by default: the
/// preset voices keep exactly the level they had.
Float32List normalizeLoudness(Float32List samples, int sampleRate,
    {double targetDb = speechLevelDb,
    double maxGain = 6,
    bool fitPeaks = false}) {
  if (samples.isEmpty) return samples;
  final rms = _speechRms(samples, sampleRate);
  if (rms <= 0) return samples; // silence stays silence
  var gain = (math.pow(10, targetDb / 20) / rms).clamp(0.5, maxGain).toDouble();
  if (fitPeaks) {
    final peak = _highPeak(samples);
    if (peak > 0) gain = math.min(gain, _ceiling / peak);
  }

  // How much each sample must be turned down to stay under the ceiling...
  final n = samples.length;
  final need = Float64List(n);
  for (var i = 0; i < n; i++) {
    final a = samples[i].abs() * gain;
    need[i] = a > _ceiling ? _ceiling / a : 1.0;
  }
  // ...smoothed so it ramps down over 2 ms before a peak (backward pass)
  // and recovers over 50 ms after it (forward pass). Each pass only ever
  // lowers the value, so no sample can end up over the ceiling.
  final attack = 1 / math.max(1, sampleRate * 0.002);
  final release = 1 / math.max(1, sampleRate * 0.05);
  for (var i = n - 2; i >= 0; i--) {
    need[i] = math.min(need[i], need[i + 1] + attack);
  }
  for (var i = 1; i < n; i++) {
    need[i] = math.min(need[i], need[i - 1] + release);
  }
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = samples[i] * gain * need[i];
  }
  return out;
}

/// Root-mean-square level of the parts that are speech (30 ms frames
/// above -50 dB), so pauses don't make a sentence seem quieter than it is.
double _speechRms(Float32List x, int sampleRate) {
  final frame = math.max(1, (sampleRate * 0.03).round());
  const floor = 0.00316; // -50 dB
  var sum = 0.0, count = 0;
  for (var start = 0; start < x.length; start += frame) {
    final end = math.min(start + frame, x.length);
    var e = 0.0;
    for (var i = start; i < end; i++) {
      e += x[i] * x[i];
    }
    if (math.sqrt(e / (end - start)) < floor) continue;
    sum += e;
    count += end - start;
  }
  return count == 0 ? 0 : math.sqrt(sum / count);
}

/// The level 99.9% of the samples stay under (found on a coarse histogram).
double _highPeak(Float32List x) {
  const bins = 2048;
  final hist = Int32List(bins + 1);
  var top = 0.0;
  for (final v in x) {
    final a = v.abs();
    if (a > top) top = a;
  }
  if (top <= 0) return 0;
  for (final v in x) {
    hist[(v.abs() / top * bins).floor()]++;
  }
  final allowed = (x.length * 0.001).floor();
  var above = 0;
  for (var i = bins; i >= 0; i--) {
    above += hist[i];
    if (above > allowed) return (i + 1) / bins * top;
  }
  return top;
}
