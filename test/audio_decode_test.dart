import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audiobook/audio/audio_decode.dart';
import 'package:audiobook/audio/voice_sample.dart';
import 'package:audiobook/services/clone_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/wav_gen.dart';

/// MP3 import for voice cloning. Fixtures in test/fixtures/voice_mp3 were
/// made by LAME (via `lameenc`, tool/make_mp3_fixtures.py) from a synthetic
/// voiced tone: 140 Hz fundamental, ~70 % voiced. LAME is independent of the
/// Dart decoder under test; against the source signal the decode reached
/// 24-30 dB SNR (checked once by hand, lag 1105 samples = encoder delay).
void main() {
  Uint8List fx(String n) => File('test/fixtures/voice_mp3/$n').readAsBytesSync();

  /// Power of [x] at [hz] (Goertzel-style single-bin DFT).
  double power(Float32List x, int rate, double hz) {
    var re = 0.0, im = 0.0;
    final w = 2 * math.pi * hz / rate;
    for (var i = 0; i < x.length; i++) {
      re += x[i] * math.cos(w * i);
      im -= x[i] * math.sin(w * i);
    }
    return (re * re + im * im) / x.length;
  }

  group('MPEG-1 files decode to the right audio', () {
    for (final (name, rate, ch, secs) in [
      ('mono_44k_64k.mp3', 44100, 1, 6.0),
      ('stereo_44k_128k.mp3', 44100, 2, 5.0),
      ('stereo_48k_192k.mp3', 48000, 2, 5.0),
      ('mono_32k_48k.mp3', 32000, 1, 6.0),
    ]) {
      test(name, () {
        final a = decodeAudio(fx(name));
        expect(a.sampleRate, rate);
        expect(a.channels, ch);
        expect(a.seconds, closeTo(secs, 0.15));
        final x = a.mono;
        final p140 = power(x, rate, 140);
        expect(p140, greaterThan(20 * power(x, rate, 115)));
        expect(p140, greaterThan(20 * power(x, rate, 170)));
      });
    }
  });

  test('an MP3 goes through the same preparation as a WAV', () {
    final r = inspectBytes(fx('mono_44k_64k.mp3'));
    expect(r.error, isNull);
    expect(r.blocked, isFalse, reason: r.blockers.join('; '));
    final clip = r.prepared!;
    expect(clip.sampleRate, sampleRateForCloning);
    expect(clip.seconds, inInclusiveRange(3.0, maxClipSeconds));
    // Same bytes, same clip (the voice id depends on this hash).
    expect(inspectBytes(fx('mono_44k_64k.mp3')).prepared!.hash, clip.hash);
    final st = inspectBytes(fx('stereo_48k_192k.mp3'));
    expect(st.blocked, isFalse, reason: st.blockers.join('; '));
    expect(st.prepared!.sampleRate, sampleRateForCloning);
  });

  test('WAV files still decode through decodeAudio', () {
    final wav = wavBytes(speechLike(seconds: 4), rate: 24000);
    final a = decodeAudio(wav);
    expect(a.sampleRate, 24000);
    expect(a.seconds, closeTo(4, 0.01));
  });

  group('files that cannot be used say so', () {
    String err(Uint8List b) {
      try {
        decodeAudio(b);
      } on VoiceSampleError catch (e) {
        return e.message;
      }
      fail('expected a VoiceSampleError');
    }

    test('MPEG-2 and 2.5 (low sample rates) are refused, not played as noise',
        () {
      for (final (n, khz) in [
        ('mono_22k_32k.mp3', '22.05'),
        ('mono_16k_24k.mp3', '16'),
        ('mono_11k_16k.mp3', '11.03'),
      ]) {
        final m = err(fx(n));
        expect(m, contains('$khz kHz'), reason: n);
        expect(m, contains('44.1'), reason: n);
      }
    });

    test('empty, tiny and garbage input', () {
      expect(err(Uint8List(0)), contains('empty'));
      expect(err(Uint8List.fromList([0xFF, 0xFB, 0x90])), contains('empty'));
      final noise = Uint8List.fromList(
          List.generate(5000, (i) => (i * 7919 + 13) & 0xFF));
      expect(err(noise), contains('does not look like an audio file'));
      // An ID3 tag with nothing after it.
      final tagOnly = Uint8List(200)..setAll(0, 'ID3\x04\x00\x00\x00\x00\x00\x40'.codeUnits);
      expect(err(tagOnly), contains('No MP3 audio'));
    });

    test('sync bytes inside random data are not an MP3', () {
      final b = Uint8List(4000);
      for (var i = 0; i < b.length; i++) {
        b[i] = (i * 31) & 0xFF;
      }
      b.setAll(100, [0xFF, 0xFB, 0x90, 0x00]);
      b.setAll(0, 'ID3\x04\x00\x00\x00\x00\x00\x00'.codeUnits);
      expect(err(b), contains('No MP3 audio'));
    });

    test('truncated: cut off after a second is judged on what is left', () {
      final whole = fx('mono_44k_64k.mp3');
      final cut = Uint8List.sublistView(whole, 0, 9000); // ~1.1 s
      final a = decodeAudio(cut);
      expect(a.seconds, lessThan(1.5));
      final r = inspectBytes(cut);
      expect(r.blocked, isTrue);
      expect(r.blockers.join(' '), contains('seconds of speech'));
    });

    test('truncated: cut off before any real audio', () {
      final whole = fx('mono_44k_64k.mp3');
      expect(err(Uint8List.sublistView(whole, 0, 700)), contains('damaged'));
    });

    test('corrupt in the middle never crashes', () {
      final b = Uint8List.fromList(fx('stereo_44k_128k.mp3'));
      for (var i = 20000; i < 30000; i++) {
        b[i] = (b[i] * 5 + 3) & 0xFF;
      }
      final r = inspectBytes(b); // must return, not throw
      expect(r.error != null || r.prepared != null || r.blocked, isTrue);
      // And flipping every byte in a short file also only errors cleanly.
      final tiny = Uint8List.fromList(Uint8List.sublistView(fx('mono_44k_64k.mp3'), 0, 3000));
      for (var i = 0; i < tiny.length; i += 2) {
        tiny[i] ^= 0x5A;
      }
      expect(() => inspectBytes(tiny), returnsNormally);
    });

    test('MPEG Layer II, AAC (ADTS), protected M4A, WMA, M4A, FLAC', () {
      final l2 = Uint8List(1000)..setAll(0, [0xFF, 0xFD, 0x90, 0x00]);
      expect(err(l2), contains('Layer I or II'));
      final adts = Uint8List(1000)..setAll(0, [0xFF, 0xF1, 0x50, 0x80]);
      expect(err(adts), contains('AAC'));
      Uint8List ftyp(String brand) => Uint8List(100)
        ..setAll(4, 'ftyp$brand'.codeUnits);
      expect(err(ftyp('M4P ')), contains('copy-protected'));
      expect(err(ftyp('M4A ')), contains('M4A'));
      expect(err(ftyp('M4A ')), contains('MP3 or WAV'));
      expect(err(Uint8List(100)..setAll(0, [0x30, 0x26, 0xB2, 0x75])),
          contains('WMA'));
      expect(err(Uint8List(100)..setAll(0, 'fLaC'.codeUnits)), contains('FLAC'));
    });

    test('longer than five minutes is refused before decoding', () {
      // 128 kbps / 44.1 kHz frames: 417 bytes, 26 ms each; 12000 = 313 s.
      final f = Uint8List(417)..setAll(0, [0xFF, 0xFB, 0x90, 0x00]);
      final b = BytesBuilder();
      for (var i = 0; i < 12000; i++) {
        b.add(f);
      }
      expect(err(b.toBytes()), contains('longer than 5 minutes'));
    });
  });

  test('an ID3v2 tag (with a fake frame sync inside) is skipped', () {
    final tagBody = Uint8List(600);
    tagBody.setAll(50, [0xFF, 0xFB, 0x90, 0x00, 0xFF, 0xFB, 0x90, 0x00]);
    final tag = BytesBuilder()
      ..add('ID3\x04\x00\x00'.codeUnits)
      ..add([0, 0, 4, 88]) // syncsafe 600
      ..add(tagBody);
    final b = BytesBuilder()
      ..add(tag.toBytes())
      ..add(fx('mono_44k_64k.mp3'));
    final a = decodeAudio(b.toBytes());
    expect(a.seconds, closeTo(6, 0.15));
  });

  test('only the first minute of a long file is decoded', () {
    final one = fx('mono_44k_64k.mp3');
    final b = BytesBuilder();
    for (var i = 0; i < 12; i++) {
      b.add(one); // ~72 s
    }
    final bytes = b.toBytes();
    final scan = scanMp3(bytes);
    expect(scan.seconds, greaterThan(70));
    expect(scan.decodeEnd, lessThan(scan.end));
    final a = decodeMp3(bytes);
    expect(a.seconds, closeTo(maxDecodeSeconds, 1.5));
  });
}
