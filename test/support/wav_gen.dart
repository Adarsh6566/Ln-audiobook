// Generated WAVs for the cloning tests: no recordings are checked in.
import 'dart:math' as math;
import 'dart:typed_data';

/// A "voice-like" clip: bursts of harmonic tone (words) separated by gaps,
/// over optional background noise. [rate] and [channels] choose the format.
Float32List speechLike(
    {double seconds = 10,
    int rate = 24000,
    double level = 0.5,
    double noise = 0.001,
    double lead = 0.5,
    double tail = 0.5,
    int seed = 1}) {
  final rnd = math.Random(seed);
  final n = (seconds * rate).round();
  final x = Float32List(n);
  for (var i = 0; i < n; i++) {
    final t = i / rate;
    var v = (rnd.nextDouble() * 2 - 1) * noise;
    final speaking = t > lead && t < seconds - tail;
    // Word bursts: 0.4 s on, 0.15 s off.
    final phase = (t - lead) % 0.55;
    if (speaking && phase < 0.4) {
      final env = math.sin(math.pi * phase / 0.4);
      const f0 = 140.0;
      var s = 0.0;
      for (var h = 1; h <= 6; h++) {
        s += math.sin(2 * math.pi * f0 * h * t) / h;
      }
      v += level * env * s / 1.6;
    }
    x[i] = v;
  }
  return x;
}

/// RIFF/WAVE bytes. [bits] 8/16/24/32 PCM, or 33 for 32-bit float.
/// [declaredData] overrides the data chunk size (to simulate bad headers).
Uint8List wavBytes(Float32List mono,
    {int rate = 24000,
    int channels = 1,
    int bits = 16,
    int? declaredData,
    int format = 1,
    bool extensible = false}) {
  final isFloat = bits == 33;
  final bps = (isFloat ? 32 : bits) ~/ 8;
  final data = mono.length * channels * bps;
  final fmtSize = extensible ? 40 : 16;
  final b = ByteData(12 + 8 + fmtSize + 8 + data);
  void tag(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, b.lengthInBytes - 8, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, fmtSize, Endian.little);
  b.setUint16(20, extensible ? 0xFFFE : (isFloat ? 3 : format), Endian.little);
  b.setUint16(22, channels, Endian.little);
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate * channels * bps, Endian.little);
  b.setUint16(32, channels * bps, Endian.little);
  b.setUint16(34, isFloat ? 32 : bits, Endian.little);
  if (extensible) {
    b.setUint16(36, 22, Endian.little);
    b.setUint16(38, isFloat ? 32 : bits, Endian.little);
    b.setUint16(44, isFloat ? 3 : 1, Endian.little); // sub-format
  }
  final d = 20 + fmtSize;
  tag(d, 'data');
  b.setUint32(d + 4, declaredData ?? data, Endian.little);
  var o = d + 8;
  for (final v in mono) {
    for (var c = 0; c < channels; c++) {
      final s = v.clamp(-1.0, 1.0);
      switch (bits) {
        case 8:
          b.setUint8(o, (s * 127 + 128).round());
        case 16:
          b.setInt16(o, (s * 32767).round(), Endian.little);
        case 24:
          final x = (s * 8388607).round() & 0xFFFFFF;
          b.setUint8(o, x & 0xFF);
          b.setUint8(o + 1, (x >> 8) & 0xFF);
          b.setUint8(o + 2, (x >> 16) & 0xFF);
        case 32:
          b.setInt32(o, (s * 2147483647).round(), Endian.little);
        default:
          b.setFloat32(o, s, Endian.little);
      }
      o += bps;
    }
  }
  return b.buffer.asUint8List();
}
