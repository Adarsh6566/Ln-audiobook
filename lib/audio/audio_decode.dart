/// Picks the decoder for a voice recording: WAV (voice_sample.dart) or MP3.
/// Pure Dart (bytes in, samples out) so it is unit-tested on generated files.
///
/// MP3 is decoded by `glint_audio_pure` (pure Dart, MIT, no native code, so
/// the same code runs on Android arm64 and Windows and nothing is uploaded).
/// Read before trusting it (see docs/voice-cloning.md): it decodes MPEG-1
/// Layer III only (32, 44.1 and 48 kHz), skips any other frame silently,
/// buffers every sample as a boxed double and swallows corrupt frames. So this
/// file does its own frame walk first to
///  - refuse MPEG-2/2.5 (22.05, 24, 16 kHz...), Layer I/II and AAC with a
///    message instead of returning silence or noise,
///  - measure the real length and refuse recordings over [maxImportSeconds],
///  - hand the decoder only the first [maxDecodeSeconds] (memory),
///  - tell damaged files from usable ones.
/// M4A/AAC is not decodable here and stays refused.
library;

import 'dart:typed_data';

import 'package:glint_audio_pure/glint_audio_pure.dart';

import 'voice_sample.dart';

/// Only this much of an MP3 is decoded. The kept clip is at most
/// [maxClipSeconds] long; the rest is margin for a quiet start. It bounds
/// memory (the decoder holds ~24 bytes per sample in a growable list).
const maxDecodeSeconds = 60.0;

/// Decodes WAV or MP3 [bytes]; anything else throws a [VoiceSampleError]
/// that says what to do.
DecodedAudio decodeAudio(Uint8List bytes) {
  if (bytes.length < 12) {
    throw const VoiceSampleError('That file is empty or too short to be audio.');
  }
  final riff = bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 &&
      bytes[3] == 0x46;
  if (!riff && sniffOtherFormat(bytes) == 'MP3') return decodeMp3(bytes);
  return decodeWav(bytes);
}

/// What the frame walk learned about an MP3 stream.
class Mp3Scan {
  final int sampleRate;
  final int channels;

  /// Offset of the first frame (after any ID3v2 tag).
  final int start;

  /// Offset just past the last intact frame, and past the frame that
  /// reaches [maxDecodeSeconds].
  final int end;
  final int decodeEnd;
  final int frames;
  final double seconds;

  /// True when the file stops before its last frame is complete, or the
  /// frames stop being valid well before the end of the file.
  final bool truncated;

  const Mp3Scan(this.sampleRate, this.channels, this.start, this.end,
      this.decodeEnd, this.frames, this.seconds, this.truncated);
}

class _Hdr {
  final int version; // 3 = MPEG-1, 2 = MPEG-2, 0 = MPEG-2.5
  final int layer; // 1 = Layer III, 2 = II, 3 = I (as coded in the header)
  final int kbps, sampleRate, channels, length;
  const _Hdr(this.version, this.layer, this.kbps, this.sampleRate,
      this.channels, this.length);
}

const _kbps1 = [32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
const _kbps2 = [8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
const _rates1 = [44100, 48000, 32000];

/// Parses a frame header at [o], or null if it is not a plausible one.
_Hdr? _header(Uint8List b, int o) {
  if (o + 4 > b.length || b[o] != 0xFF || (b[o + 1] & 0xE0) != 0xE0) {
    return null;
  }
  final version = (b[o + 1] >> 3) & 3;
  final layer = (b[o + 1] >> 1) & 3;
  final br = (b[o + 2] >> 4) & 15;
  final sr = (b[o + 2] >> 2) & 3;
  if (version == 1 || layer == 0 || br == 0 || br == 15 || sr == 3) return null;
  final pad = (b[o + 2] >> 1) & 1;
  final channels = ((b[o + 3] >> 6) & 3) == 3 ? 1 : 2;
  final rate = _rates1[sr] ~/ (version == 3 ? 1 : version == 2 ? 2 : 4);
  final int kbps, length;
  if (layer == 1) {
    // Layer III: 1152 samples per frame in MPEG-1, 576 in MPEG-2/2.5.
    kbps = (version == 3 ? _kbps1 : _kbps2)[br - 1];
    length = (version == 3 ? 144 : 72) * kbps * 1000 ~/ rate + pad;
  } else {
    kbps = 0;
    length = 0; // Layer I/II: recognised, never walked
  }
  return _Hdr(version, layer, kbps, rate, channels, length);
}

/// Bytes of ID3v2 tag at the start (0 if none).
int _id3Length(Uint8List b) {
  if (b.length >= 10 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) {
    final size = (b[6] & 0x7F) << 21 |
        (b[7] & 0x7F) << 14 |
        (b[8] & 0x7F) << 7 |
        (b[9] & 0x7F);
    final footer = (b[5] & 0x10) != 0 ? 10 : 0;
    return 10 + size + footer;
  }
  return 0;
}

/// Walks the frames of [b] and describes the stream; throws a
/// [VoiceSampleError] for files that are not usable MP3 audio.
Mp3Scan scanMp3(Uint8List b) {
  var o = _id3Length(b);
  // ADTS AAC shares the sync bits with MP3 but has layer bits 00.
  if (o < b.length - 1 && b[o] == 0xFF && (b[o + 1] & 0xF6) == 0xF0) {
    throw const VoiceSampleError('This is AAC audio, which the app cannot '
        'read yet. Export the recording as MP3 or WAV and import that.');
  }
  // Find a first frame that is confirmed by a second one right after it, so
  // a stray FF Ex in tag data or an album picture is not mistaken for one.
  _Hdr? first;
  final limit = b.length;
  var scanned = 0;
  while (o + 4 <= limit && scanned < 2 * 1024 * 1024) {
    final h = _header(b, o);
    if (h != null && h.layer != 1) {
      throw const VoiceSampleError('This audio is MPEG Layer I or II, not '
          'MP3. Export the recording as MP3 or WAV and import that.');
    }
    if (h != null) {
      final next = o + h.length;
      final confirmed = next + 4 > limit || _header(b, next) != null;
      if (confirmed && next <= limit + 1) {
        first = h;
        break;
      }
    }
    o++;
    scanned++;
  }
  if (first == null) {
    throw const VoiceSampleError('No MP3 audio was found in that file. It '
        'may be damaged or not really an MP3.');
  }
  if (first.version != 3) {
    throw VoiceSampleError('This MP3 is recorded at '
        '${_khz(first.sampleRate)} kHz, which the app cannot read yet (it '
        'reads MP3s at 32, 44.1 and 48 kHz). Export it as WAV, or as an MP3 '
        'at 44.1 kHz, and import that.');
  }

  final spf = first.version == 3 ? 1152 : 576;
  final start = o;
  var frames = 0;
  var decodeEnd = -1;
  var end = o;
  var truncated = false;
  while (true) {
    final h = _header(b, o);
    if (h == null || h.layer != 1 || h.sampleRate != first.sampleRate) break;
    if (o + h.length > b.length) {
      truncated = true; // last frame cut off
      break;
    }
    o += h.length;
    end = o;
    frames++;
    if (decodeEnd < 0 && frames * spf / first.sampleRate >= maxDecodeSeconds) {
      decodeEnd = end;
    }
    final secs = frames * spf / first.sampleRate;
    if (secs > maxImportSeconds) {
      throw const VoiceSampleError('That recording is longer than 5 minutes. '
          'Import a clip of 10 to 30 seconds of clear speech.');
    }
  }
  // Frames stopped before the file did: ignore a normal ID3v1 / APE trailer,
  // call anything bigger damage.
  final trailer = b.length - end;
  final hasId3v1 = trailer >= 128 &&
      b[end] == 0x54 && b[end + 1] == 0x41 && b[end + 2] == 0x47;
  if (!truncated && trailer > (hasId3v1 ? 128 : 0) + 4096) truncated = true;
  if (frames < 4) {
    throw const VoiceSampleError('That MP3 is damaged or cut off before any '
        'speech. Export it again or import a WAV.');
  }
  return Mp3Scan(first.sampleRate, first.channels, start, end,
      decodeEnd < 0 ? end : decodeEnd, frames, frames * spf / first.sampleRate,
      truncated);
}

String _khz(int hz) {
  final k = hz / 1000;
  return k == k.roundToDouble() ? '${k.round()}' : k.toStringAsFixed(2);
}

/// Decodes an MPEG-1 Layer III file. A damaged or truncated file yields the
/// part that decodes (the usual speech checks then judge it); one with
/// nothing usable throws.
DecodedAudio decodeMp3(Uint8List bytes) {
  final scan = scanMp3(bytes);
  final Mp3Pcm pcm;
  try {
    pcm = mp3Decode(Uint8List.sublistView(bytes, scan.start, scan.decodeEnd));
  } catch (_) {
    throw const VoiceSampleError('That MP3 could not be decoded. It may be '
        'damaged or use an unusual encoding. Export it as WAV and import '
        'that.');
  }
  if (pcm.samples.isEmpty || pcm.channels < 1) {
    throw const VoiceSampleError('That MP3 could not be decoded. It may be '
        'damaged or protected. Export it as WAV and import that.');
  }
  final out = Float32List(pcm.samples.length);
  for (var i = 0; i < out.length; i++) {
    final v = pcm.samples[i];
    out[i] = v.isFinite ? v.clamp(-1.0, 1.0) : 0;
  }
  return DecodedAudio(out, pcm.sampleRate, pcm.channels);
}
