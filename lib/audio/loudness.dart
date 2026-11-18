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
Float32List normalizeLoudness(Float32List samples, int sampleRate,
    {double targetDb = speechLevelDb, double maxGain = 6}) {
  if (samples.isEmpty) return samples;
  final rms = _speechRms(samples, sampleRate);
  if (rms <= 0) return samples; // silence stays silence
  final gain = (math.pow(10, targetDb / 20) / rms).clamp(0.5, maxGain).toDouble();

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
