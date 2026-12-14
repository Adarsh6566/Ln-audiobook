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

/// Length in seconds of the WAV [file] if it is a complete 16-bit mono PCM
/// file at [sampleRate] written by [writeWav]; null if it is cut short,
/// holds no audio, or was written at another rate (a 24 kHz voice played as
/// 22.05 kHz comes out slow and low). Reads only the 44 byte header.
Future<double?> wavSeconds(File file, int sampleRate) async {
  final raf = await file.open();
  try {
    final total = await raf.length();
    if (total <= 44) return null;
    final head = ByteData.sublistView(await raf.read(44));
    String tag(int o) =>
        String.fromCharCodes([for (var i = 0; i < 4; i++) head.getUint8(o + i)]);
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE' || tag(12) != 'fmt ' || tag(36) != 'data') {
      return null;
    }
    if (head.getUint16(20, Endian.little) != 1 ||
        head.getUint16(22, Endian.little) != 1 ||
        head.getUint16(34, Endian.little) != 16 ||
        head.getUint32(24, Endian.little) != sampleRate) {
      return null;
    }
    final data = head.getUint32(40, Endian.little);
    if (data == 0 || data.isOdd || data != total - 44) return null;
    if (head.getUint32(4, Endian.little) != 36 + data) return null;
    return data / 2 / sampleRate;
  } finally {
    await raf.close();
  }
}
