// What the player and the chapter cache rely on: the WAV header carries the
// model's real sample rate, and a cut-short or foreign file is never reused.
import 'dart:io';
import 'dart:typed_data';

import 'package:audiobook/audio/wav.dart';
import 'package:flutter_test/flutter_test.dart';

Float32List tone(int n) =>
    Float32List.fromList([for (var i = 0; i < n; i++) 0.4 * (i % 80 < 40 ? 1 : -1)]);

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('wavint'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('the header states the model rate, so a 24 kHz voice is not played as 22.05 kHz', () async {
    final f = File('${dir.path}/a.wav');
    await writeWav(f, tone(24000), 24000);
    final b = ByteData.sublistView(await f.readAsBytes());
    expect(b.getUint32(24, Endian.little), 24000);
    expect(b.getUint32(28, Endian.little), 48000); // byte rate
    expect(b.getUint16(22, Endian.little), 1); // mono
    expect(b.getUint16(34, Endian.little), 16);
    expect(await wavSeconds(f, 24000), closeTo(1.0, 1e-9));
  });

  test('a complete file of the right rate is reused', () async {
    final f = File('${dir.path}/ok.wav');
    await writeWav(f, tone(12000), 24000);
    expect(await wavSeconds(f, 24000), closeTo(0.5, 1e-9));
  });

  test('a file cut short is not reused', () async {
    final f = File('${dir.path}/cut.wav');
    await writeWav(f, tone(24000), 24000);
    final bytes = await f.readAsBytes();
    for (final keep in [bytes.length - 1, bytes.length - 2, bytes.length ~/ 2, 100, 45]) {
      await f.writeAsBytes(bytes.sublist(0, keep));
      expect(await wavSeconds(f, 24000), isNull, reason: 'kept $keep bytes');
    }
  });

  test('a header only, an empty file and junk are not reused', () async {
    final f = File('${dir.path}/x.wav');
    await f.writeAsBytes(Uint8List(0));
    expect(await wavSeconds(f, 24000), isNull);
    await f.writeAsBytes(Uint8List(44));
    expect(await wavSeconds(f, 24000), isNull);
    await f.writeAsBytes(Uint8List.fromList(List.filled(5000, 7)));
    expect(await wavSeconds(f, 24000), isNull);
  });

  test('audio written at another rate is not reused (a voice switch)', () async {
    final f = File('${dir.path}/r.wav');
    await writeWav(f, tone(22050), 22050);
    expect(await wavSeconds(f, 24000), isNull);
    expect(await wavSeconds(f, 22050), closeTo(1.0, 1e-9));
  });
}
