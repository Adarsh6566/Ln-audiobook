import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audiobook/audio/voice_sample.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/wav_gen.dart';

double peakOf(Float32List x) => x.fold(0.0, (m, v) => math.max(m, v.abs()));

void main() {
  group('decodeWav', () {
    final clip = speechLike(seconds: 2);
    test('reads 8, 16, 24 and 32-bit PCM and 32-bit float', () {
      for (final bits in [8, 16, 24, 32, 33]) {
        final d = decodeWav(wavBytes(clip, bits: bits));
        expect(d.sampleRate, 24000, reason: '$bits');
        expect(d.channels, 1);
        expect(d.frames, clip.length);
        // Round trip within quantisation (8-bit is coarse).
        var worst = 0.0;
        for (var i = 0; i < clip.length; i++) {
          worst = math.max(worst, (d.samples[i] - clip[i]).abs());
        }
        expect(worst, lessThan(bits == 8 ? 0.02 : 0.001), reason: '$bits');
      }
    });

    test('reads stereo and extensible headers; mono mix averages channels', () {
      final d = decodeWav(
          wavBytes(clip, channels: 2, rate: 44100, extensible: true, bits: 16));
      expect(d.channels, 2);
      expect(d.sampleRate, 44100);
      expect(d.mono.length, clip.length);
      expect((d.mono[5000] - clip[5000]).abs(), lessThan(0.001));
    });

    test('a data size that is too big (unfinished recording) reads to the end',
        () {
      final d = decodeWav(wavBytes(clip, declaredData: 0xFFFFFFFF));
      expect(d.frames, clip.length);
    });

    test('refuses empty, garbage and known non-WAV formats with advice', () {
      expect(() => decodeWav(Uint8List(0)), throwsA(isA<VoiceSampleError>()));
      expect(() => decodeWav(Uint8List.fromList(List.filled(100, 7))),
          throwsA(isA<VoiceSampleError>()));
      for (final (magic, name) in [
        ('ID3\x04rest.....', 'MP3'),
        ('fLaC....rest.....', 'FLAC'),
        ('OggS....rest.....', 'Ogg'),
        ('\x00\x00\x00\x20ftypM4A ', 'M4A'),
      ]) {
        final bytes = Uint8List.fromList(magic.codeUnits);
        expect(
            () => decodeWav(bytes),
            throwsA(predicate((e) =>
                e is VoiceSampleError &&
                e.message.contains(name) &&
                e.message.contains('WAV'))),
            reason: name);
      }
    });

    test('refuses compressed WAV encodings, a damaged header and no audio', () {
      expect(() => decodeWav(wavBytes(clip, format: 2)),
          throwsA(isA<VoiceSampleError>()));
      final bytes = wavBytes(clip);
      expect(() => decodeWav(Uint8List.sublistView(bytes, 0, 30)),
          throwsA(isA<VoiceSampleError>()));
      expect(() => decodeWav(wavBytes(Float32List(0))),
          throwsA(isA<VoiceSampleError>()));
    });

    test('refuses a recording longer than five minutes', () {
      final long = Float32List(8000 * 301);
      expect(() => decodeWav(wavBytes(long, rate: 8000, bits: 8)),
          throwsA(isA<VoiceSampleError>()));
    });

    test('NaN and infinity in float WAVs become silence, not poison', () {
      final bad = Float32List.fromList([double.nan, double.infinity, 0.5]);
      final b = wavBytes(bad, bits: 33);
      // Float samples are written as-is by the generator (clamp keeps NaN out
      // of range checks), so patch the bytes directly.
      final bd = ByteData.sublistView(b);
      bd.setFloat32(b.length - 12, double.nan, Endian.little);
      bd.setFloat32(b.length - 8, double.infinity, Endian.little);
      final d = decodeWav(b);
      expect(d.samples[0], 0);
      expect(d.samples[1], 0);
      expect(d.samples[2], closeTo(0.5, 1e-6));
    });
  });

  group('analyze and validate', () {
    List<SampleIssue> issuesFor(Float32List x, {int rate = 24000}) =>
        validate(analyze(DecodedAudio(x, rate, 1)));

    test('a clean 10 second clip has no issues', () {
      expect(issuesFor(speechLike(seconds: 16)), isEmpty);
    });

    test('silence is blocked', () {
      final issues = issuesFor(Float32List(24000 * 10));
      expect(issues.single.blocking, isTrue);
      expect(issues.single.message, contains('silent'));
    });

    test('too little speech is blocked, a short one is only advised', () {
      final tiny = issuesFor(speechLike(seconds: 2.2, lead: 0.2, tail: 0.1));
      expect(tiny.any((i) => i.blocking && i.message.contains('seconds')),
          isTrue);
      final short = issuesFor(speechLike(seconds: 6, lead: 0.2, tail: 0.2));
      expect(short.any((i) => i.blocking), isFalse);
      expect(short.any((i) => i.message.contains('closer voice')), isTrue);
    });

    test('heavy clipping is blocked, mild clipping is advice', () {
      final loud = speechLike(seconds: 16, level: 4);
      expect(issuesFor(loud).any((i) => i.blocking && i.message.contains('distorted')),
          isTrue);
      final mild = speechLike(seconds: 16, level: 0.8);
      final x = Float32List.fromList(mild);
      for (var i = 0; i < x.length; i += 150) {
        x[i] = 1.0; // ~0.7% of samples
      }
      final issues = issuesFor(x);
      expect(issues.any((i) => i.blocking), isFalse);
      expect(issues.any((i) => i.message.contains('clipped')), isTrue);
    });

    test('noise: blocked when it swamps the voice, advised when noticeable', () {
      expect(
          issuesFor(speechLike(seconds: 16, level: 0.1, noise: 0.15))
              .any((i) => i.blocking && i.message.contains('noise')),
          isTrue);
      final mid = issuesFor(speechLike(seconds: 16, level: 0.3, noise: 0.08));
      expect(mid.any((i) => i.blocking), isFalse);
      expect(mid.any((i) => i.message.contains('noise')), isTrue);
    });

    test('a quiet but clean recording is accepted', () {
      expect(issuesFor(speechLike(seconds: 16, level: 0.02, noise: 0.0002)),
          isEmpty);
    });
  });

  group('prepare', () {
    test('48 kHz stereo becomes 24 kHz mono, trimmed and levelled', () {
      final src = speechLike(seconds: 12, rate: 48000, level: 0.2, lead: 2, tail: 3);
      final audio = decodeWav(wavBytes(src, rate: 48000, channels: 2));
      final prep = prepare(audio);
      expect(prep.sampleRate, 24000);
      // ~7 s of speech + 2 x 0.16 s margin; the 2 s lead and 3 s tail are gone.
      expect(prep.seconds, inInclusiveRange(6.8, 7.8));
      expect(peakOf(prep.samples), closeTo(0.708, 0.01));
      expect(prep.samples.first.abs(), lessThan(0.01)); // faded edges
      expect(prep.samples.last.abs(), lessThan(0.01));
    });

    test('long recordings are capped at 20 seconds', () {
      final prep = prepare(DecodedAudio(speechLike(seconds: 60), 24000, 1));
      expect(prep.seconds, closeTo(maxClipSeconds, 0.05));
    });

    test('DC offset is removed', () {
      final x = speechLike(seconds: 10);
      final shifted = Float32List.fromList([for (final v in x) v + 0.2]);
      final prep = prepare(DecodedAudio(shifted, 24000, 1));
      final mean = prep.samples.fold(0.0, (a, v) => a + v) / prep.samples.length;
      expect(mean.abs(), lessThan(0.01));
    });

    test('hash is stable, and different for different audio', () {
      final a = prepare(DecodedAudio(speechLike(seconds: 10), 24000, 1));
      final b = prepare(DecodedAudio(speechLike(seconds: 10), 24000, 1));
      final c = prepare(DecodedAudio(speechLike(seconds: 10, seed: 2, level: 0.4), 24000, 1));
      expect(a.hash, b.hash);
      expect(a.hash, isNot(c.hash));
      expect(a.hash, hasLength(12));
    });

    test('nothing but silence has no speech to keep', () {
      expect(() => prepare(DecodedAudio(Float32List(24000 * 5), 24000, 1)),
          throwsA(isA<VoiceSampleError>()));
    });

    test('the encoded clip decodes back to the same samples', () {
      final prep = prepare(DecodedAudio(speechLike(seconds: 10), 24000, 1));
      final back = decodeWav(encodeWav16(prep.samples, prep.sampleRate));
      expect(back.sampleRate, 24000);
      expect(hashSamples(back.samples), prep.hash);
    });
  });

  group('resample', () {
    Float32List tone(double hz, int rate, double seconds) => Float32List.fromList([
          for (var i = 0; i < rate * seconds; i++)
            math.sin(2 * math.pi * hz * i / rate) * 0.5
        ]);
    double rms(Float32List x, int skip) {
      var s = 0.0;
      for (var i = skip; i < x.length - skip; i++) {
        s += x[i] * x[i];
      }
      return math.sqrt(s / (x.length - 2 * skip));
    }

    test('keeps a tone below the new Nyquist, with the right length', () {
      final y = resample(tone(1000, 48000, 1), 48000, 24000);
      expect(y.length, 24000);
      expect(rms(y, 200), closeTo(0.5 / math.sqrt2, 0.02));
    });

    test('removes a tone above the new Nyquist instead of aliasing it', () {
      final y = resample(tone(18000, 48000, 1), 48000, 24000);
      expect(rms(y, 200), lessThan(0.05));
    });

    test('same rate is a no-op', () {
      final x = tone(500, 24000, 0.1);
      expect(identical(resample(x, 24000, 24000), x), isTrue);
    });

    test('upsampling 16 kHz keeps the tone', () {
      final y = resample(tone(1000, 16000, 1), 16000, 24000);
      expect(y.length, 24000);
      expect(rms(y, 200), closeTo(0.5 / math.sqrt2, 0.02));
    });
  });
}
