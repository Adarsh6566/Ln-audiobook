/// Minimal 16-bit PCM WAV writer. The player and the on-disk chapter cache
/// both consume plain WAV, so this is the only audio encoding the app needs.
library;

import 'dart:io';
import 'dart:typed_data';

Future<void> writeWav(File file, Float32List samples, int sampleRate) async {
  const channels = 1;
  const bytesPerSample = 2;
  final dataBytes = samples.length * bytesPerSample;
  final bytes = ByteData(44 + dataBytes);

  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  bytes.setUint32(4, 36 + dataBytes, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little); // PCM
  bytes.setUint16(22, channels, Endian.little);
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(28, sampleRate * channels * bytesPerSample, Endian.little);
  bytes.setUint16(32, channels * bytesPerSample, Endian.little);
  bytes.setUint16(34, bytesPerSample * 8, Endian.little);
  ascii(36, 'data');
  bytes.setUint32(40, dataBytes, Endian.little);

  for (var i = 0; i < samples.length; i++) {
    final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
    bytes.setInt16(44 + i * bytesPerSample, v, Endian.little);
  }
  await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
}

Float32List silence(Duration d, int sampleRate) =>
    Float32List((d.inMicroseconds * sampleRate) ~/ Duration.microsecondsPerSecond);

Float32List concat(List<Float32List> parts) {
  final out = Float32List(parts.fold(0, (n, p) => n + p.length));
  var offset = 0;
  for (final part in parts) {
    out.setAll(offset, part);
    offset += part.length;
  }
  return out;
}
