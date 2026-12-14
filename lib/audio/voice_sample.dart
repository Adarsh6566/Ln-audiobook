/// Turns a user's recording into the reference clip a cloning voice needs:
/// decode, check it is usable, then make it mono, 24 kHz, trimmed and level.
/// Pure Dart (bytes in, samples out, no Flutter or IO) so it is unit-tested
/// on generated WAVs.
///
/// This file decodes WAV; MP3 is decoded in audio_decode.dart (pure-Dart
/// decoder, no native code). Playback uses the platform players, which cannot
/// hand back samples, so every other format (M4A/AAC, FLAC, Ogg...) is
/// recognised from its bytes and refused with a message that says what to do
/// instead.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'denoise.dart';

/// Rate the clip is stored at: Pocket TTS works at 24 kHz.
const sampleRateForCloning = 24000;

/// A recording is refused above this length (decoding 10 minutes of stereo
/// 48 kHz float is already ~230 MB); the clip kept is far shorter.
const maxImportSeconds = 300;

/// Longest clip kept after preparation. More audio does not clone better
/// and makes every first sentence slower.
const maxClipSeconds = 20.0;

/// Speech shorter than this cannot be cloned; below [recommendedSpeechSeconds]
/// the voice will be rougher.
const minSpeechSeconds = 3.0;
const recommendedSpeechSeconds = 8.0;

/// A problem with a recording. [blocking] ones stop the import; the rest are
/// shown as advice. [message] is written for the person importing.
class SampleIssue {
  final bool blocking;
  final String message;

  const SampleIssue(this.blocking, this.message);

  @override
  String toString() => message;
}

/// Thrown when a file cannot be used at all. `toString` is shown to the user.
class VoiceSampleError implements Exception {
  final String message;

  const VoiceSampleError(this.message);

  @override
  String toString() => message;
}

class DecodedAudio {
  /// Interleaved if [channels] > 1; use [mono] to mix down.
  final Float32List samples;
  final int sampleRate;
  final int channels;

  const DecodedAudio(this.samples, this.sampleRate, this.channels);

  int get frames => samples.length ~/ channels;
  double get seconds => frames / sampleRate;

  /// The channels averaged, unless that loses the voice: channels that are
  /// partly out of phase (two microphones a little apart, a phase-inverted
  /// export) cancel when summed and leave a thin, comb-filtered voice. If the
  /// mix is more than 6 dB below the loudest single channel, that channel is
  /// used on its own instead.
  Float32List get mono {
    if (channels == 1) return samples;
    final out = Float32List(frames);
    final energy = List<double>.filled(channels, 0);
    var mixEnergy = 0.0;
    for (var i = 0; i < out.length; i++) {
      var sum = 0.0;
      for (var c = 0; c < channels; c++) {
        final v = samples[i * channels + c];
        sum += v;
        energy[c] += v * v;
      }
      out[i] = sum / channels;
      mixEnergy += out[i] * out[i];
    }
    var loud = 0;
    for (var c = 1; c < channels; c++) {
      if (energy[c] > energy[loud]) loud = c;
    }
    // 6 dB = a quarter of the energy.
    if (mixEnergy >= energy[loud] * 0.25) return out;
    for (var i = 0; i < out.length; i++) {
      out[i] = samples[i * channels + loud];
    }
    return out;
  }
}

/// Names a non-WAV container from its first bytes, or null if unknown.
String? sniffOtherFormat(Uint8List b) {
  bool at(int i, String s) {
    if (b.length < i + s.length) return false;
    for (var k = 0; k < s.length; k++) {
      if (b[i + k] != s.codeUnitAt(k)) return false;
    }
    return true;
  }

  if (at(0, 'ID3') || (b.length > 2 && b[0] == 0xFF && (b[1] & 0xE0) == 0xE0)) {
    return 'MP3';
  }
  if (at(0, 'fLaC')) return 'FLAC';
  if (at(0, 'OggS')) return 'Ogg';
  if (at(4, 'ftyp')) return at(8, 'M4P ') ? 'M4A/MP4 (protected)' : 'M4A/MP4';
  if (b.length > 3 && b[0] == 0x30 && b[1] == 0x26 && b[2] == 0xB2 && b[3] == 0x75) {
    return 'WMA';
  }
  if (at(0, 'FORM')) return 'AIFF';
  if (b.length > 3 && b[0] == 0x1A && b[1] == 0x45 && b[2] == 0xDF) {
    return 'WebM/Matroska';
  }
  if (at(0, '#!AMR')) return 'AMR';
  return null;
}

/// Decodes a RIFF/WAVE file: PCM 8/16/24/32-bit or float 32/64-bit, any
/// channel count and rate, including "extensible" headers. A data chunk
/// whose declared size is wrong (recorders that never went back to fix it)
/// is read up to the end of the file.
DecodedAudio decodeWav(Uint8List bytes) {
  if (bytes.length < 12) {
    throw const VoiceSampleError('That file is empty or too short to be audio.');
  }
  final bd = ByteData.sublistView(bytes);
  String tag(int o) => String.fromCharCodes(bytes.sublist(o, o + 4));
  if (tag(0) != 'RIFF' || tag(8) != 'WAVE') {
    final other = sniffOtherFormat(bytes);
    if (other == 'M4A/MP4 (protected)') {
      throw const VoiceSampleError('This file is copy-protected (DRM), so '
          'the app cannot read it. Use a recording you made yourself, as WAV '
          'or MP3.');
    }
    if (other != null) {
      throw VoiceSampleError('This is $other audio, which the app cannot read '
          'yet. Export it as an MP3 or WAV file (any audio app can) and '
          'import that.');
    }
    throw const VoiceSampleError(
        'That does not look like an audio file. Import a WAV or MP3 '
        'recording.');
  }

  int? format, channels, rate, bits;
  var dataStart = -1, dataLen = 0;
  var o = 12;
  while (o + 8 <= bytes.length) {
    final id = tag(o);
    final size = bd.getUint32(o + 4, Endian.little);
    final body = o + 8;
    if (id == 'fmt ') {
      if (size < 16 || body + 16 > bytes.length) {
        throw const VoiceSampleError('The WAV header is damaged.');
      }
      format = bd.getUint16(body, Endian.little);
      channels = bd.getUint16(body + 2, Endian.little);
      rate = bd.getUint32(body + 4, Endian.little);
      bits = bd.getUint16(body + 14, Endian.little);
      if (format == 0xFFFE && size >= 26 && body + 26 <= bytes.length) {
        format = bd.getUint16(body + 24, Endian.little); // sub-format GUID
      }
    } else if (id == 'data') {
      dataStart = body;
      dataLen = math.min(size, bytes.length - body);
      break;
    }
    o = body + size + (size.isOdd ? 1 : 0);
  }
  if (format == null || dataStart < 0) {
    throw const VoiceSampleError('The WAV file has no audio in it, or its '
        'header is damaged.');
  }
  final ch = channels!, sr = rate!, bps = bits!;
  if (ch < 1 || ch > 8 || sr < 4000 || sr > 384000) {
    throw const VoiceSampleError('The WAV file has an unusual format '
        '(channels or sample rate) that the app cannot use.');
  }
  final isFloat = format == 3;
  if (!(format == 1 && const [8, 16, 24, 32].contains(bps)) &&
      !(isFloat && (bps == 32 || bps == 64))) {
    throw VoiceSampleError('This WAV is compressed or uses an unsupported '
        'encoding (format $format, $bps-bit). Export it as 16-bit PCM WAV.');
  }
  final bytesPer = bps ~/ 8;
  final frames = dataLen ~/ (bytesPer * ch);
  if (frames == 0) {
    throw const VoiceSampleError('The recording contains no audio.');
  }
  if (frames / sr > maxImportSeconds) {
    throw const VoiceSampleError('That recording is longer than 5 minutes. '
        'Import a clip of 10 to 30 seconds of clear speech.');
  }
  final out = Float32List(frames * ch);
  for (var i = 0; i < out.length; i++) {
    final p = dataStart + i * bytesPer;
    double v;
    switch (bps) {
      case 8:
        v = (bytes[p] - 128) / 128;
      case 16:
        v = bd.getInt16(p, Endian.little) / 32768;
      case 24:
        var x = bytes[p] | (bytes[p + 1] << 8) | (bytes[p + 2] << 16);
        if (x & 0x800000 != 0) x -= 0x1000000;
        v = x / 8388608;
      case 32:
        v = isFloat
            ? bd.getFloat32(p, Endian.little)
            : bd.getInt32(p, Endian.little) / 2147483648;
      default:
        v = bd.getFloat64(p, Endian.little);
    }
    out[i] = v.isFinite ? v : 0;
  }
  return DecodedAudio(out, sr, ch);
}

/// What was measured in a recording (all on the mono mix).
class SampleReport {
  final double seconds;
  final double speechSeconds;
  final double peak;

  /// Share of samples at or past full scale.
  final double clippedFraction;

  /// Speech level over background level, in dB (large = clean).
  final double snrDb;

  const SampleReport(this.seconds, this.speechSeconds, this.peak,
      this.clippedFraction, this.snrDb);
}

const _frameMs = 20;

/// Per-frame RMS of [x] in 20 ms frames.
List<double> _frameRms(Float32List x, int rate) {
  final n = rate * _frameMs ~/ 1000;
  final out = <double>[];
  for (var s = 0; s + n <= x.length; s += n) {
    var sum = 0.0;
    for (var i = s; i < s + n; i++) {
      sum += x[i] * x[i];
    }
    out.add(math.sqrt(sum / n));
  }
  return out;
}

double _percentile(List<double> sorted, double q) =>
    sorted.isEmpty ? 0 : sorted[((sorted.length - 1) * q).round()];

/// Frames louder than [threshold] times the loud-speech level count as
/// speech; the cut is relative so a quiet but clean recording passes.
({double loud, double floor, double cut}) _levels(List<double> rms) {
  final sorted = [...rms]..sort();
  final loud = _percentile(sorted, 0.9);
  final floor = _percentile(sorted, 0.1);
  // Between the noise floor and the loud level, nearer the loud end;
  // never below an absolute -60 dBFS so digital silence is never speech.
  final cut = math.max(0.001, math.max(loud * 0.1, floor * 3));
  return (loud: loud, floor: floor, cut: cut);
}

SampleReport analyze(DecodedAudio audio) {
  final x = audio.mono;
  var peak = 0.0;
  var clipped = 0;
  for (final v in x) {
    final a = v.abs();
    if (a > peak) peak = a;
    if (a >= 0.999) clipped++;
  }
  final rms = _frameRms(x, audio.sampleRate);
  final lv = _levels(rms);
  final speechFrames = rms.where((r) => r > lv.cut).length;
  final snr = lv.floor <= 1e-6
      ? 90.0
      : 20 * math.log(lv.loud / lv.floor) / math.ln10;
  return SampleReport(
      audio.seconds,
      speechFrames * _frameMs / 1000,
      peak,
      x.isEmpty ? 0 : clipped / x.length,
      lv.loud <= 0 ? 0 : snr);
}

/// Problems and advice for a recording. Any blocking issue means the clip
/// cannot be used; the others are warnings the person can ignore.
List<SampleIssue> validate(SampleReport r) {
  final out = <SampleIssue>[];
  if (r.peak < 0.01) {
    out.add(const SampleIssue(
        true, 'The recording is silent or almost silent.'));
    return out;
  }
  if (r.speechSeconds < minSpeechSeconds) {
    out.add(SampleIssue(
        true,
        'Only ${r.speechSeconds.toStringAsFixed(1)} seconds of speech found. '
        'Use at least ${minSpeechSeconds.round()} seconds; '
        '${recommendedSpeechSeconds.round()} to 20 is best.'));
  } else if (r.speechSeconds < recommendedSpeechSeconds) {
    out.add(SampleIssue(
        false,
        'Only ${r.speechSeconds.toStringAsFixed(1)} seconds of speech. It '
        'will work, but ${recommendedSpeechSeconds.round()} to 20 seconds '
        'gives a closer voice.'));
  }
  if (r.clippedFraction > 0.02) {
    out.add(const SampleIssue(
        true,
        'The recording is badly distorted (clipped). Record again, a little '
        'further from the microphone or at a lower input level.'));
  } else if (r.clippedFraction > 0.002) {
    out.add(const SampleIssue(false,
        'Some of the recording is clipped (too loud). The clone may sound '
        'harsh.'));
  }
  if (r.snrDb < 8) {
    out.add(const SampleIssue(true,
        'There is too much background noise to copy the voice. Record in a '
        'quiet room.'));
  } else if (r.snrDb < 15) {
    out.add(const SampleIssue(false,
        'There is noticeable background noise. A quieter room gives a '
        'cleaner voice.'));
  }
  if (r.seconds > 0 && r.speechSeconds / r.seconds < 0.3 && r.speechSeconds >= minSpeechSeconds) {
    out.add(const SampleIssue(false,
        'Most of the recording is silence; it will be trimmed.'));
  }
  return out;
}

class PreparedSample {
  /// Mono, [sampleRateForCloning], peak-normalised, trimmed.
  final Float32List samples;
  final int sampleRate;

  /// FNV-1a over the 16-bit samples: identifies this exact clip, so the
  /// voice id (and with it every cached audio file) changes if it does.
  final String hash;

  const PreparedSample(this.samples, this.sampleRate, this.hash);

  double get seconds => samples.length / sampleRate;
}

/// Mono, resampled, DC-free, silence trimmed (with a short margin), capped
/// at [maxClipSeconds] and levelled. Throws [VoiceSampleError] if nothing
/// speech-like remains.
PreparedSample prepare(DecodedAudio audio, {bool denoise = true}) {
  var x = resample(audio.mono, audio.sampleRate, sampleRateForCloning);
  // The cloned voice copies the reference's background noise (measured,
  // see audio/denoise.dart): reduce steady noise unless the clip is clean.
  if (denoise && _noiseDb(x) < cleanEnoughDb) x = reduceNoise(x);
  // DC offset would skew the level and add a click at the clip edges.
  var mean = 0.0;
  for (final v in x) {
    mean += v;
  }
  mean = x.isEmpty ? 0 : mean / x.length;
  if (mean != 0) {
    x = Float32List.fromList([for (final v in x) v - mean]);
  }

  final rms = _frameRms(x, sampleRateForCloning);
  final lv = _levels(rms);
  var first = rms.indexWhere((r) => r > lv.cut);
  var last = rms.lastIndexWhere((r) => r > lv.cut);
  if (first < 0) {
    throw const VoiceSampleError('No speech was found in the recording.');
  }
  const margin = 8; // 160 ms of room tone each side
  first = math.max(0, first - margin);
  last = math.min(rms.length - 1, last + margin);
  final n = sampleRateForCloning * _frameMs ~/ 1000;
  var from = first * n;
  var to = math.min(x.length, (last + 1) * n);
  final cap = (maxClipSeconds * sampleRateForCloning).round();
  if (to - from > cap) to = from + cap;
  var clip = Float32List.sublistView(x, from, to);
  clip = Float32List.fromList(clip);

  // Short fades so the cut edges cannot click.
  final fade = math.min(clip.length ~/ 2, sampleRateForCloning ~/ 100);
  for (var i = 0; i < fade; i++) {
    final g = i / fade;
    clip[i] *= g;
    clip[clip.length - 1 - i] *= g;
  }

  // Level: peak to -3 dBFS. Gentle: the model hears loudness as part of
  // the voice, but wildly different levels would clone differently.
  var peak = 0.0;
  for (final v in clip) {
    peak = math.max(peak, v.abs());
  }
  if (peak < 1e-4) {
    throw const VoiceSampleError('The recording is silent.');
  }
  final gain = 0.708 / peak;
  for (var i = 0; i < clip.length; i++) {
    // Snap to the 16-bit grid the clip is stored on, so the hash of what
    // is returned equals the hash of what is read back from the file.
    final q = (clip[i] * gain * 32768).round().clamp(-32768, 32767);
    clip[i] = q / 32768;
  }
  return PreparedSample(clip, sampleRateForCloning, hashSamples(clip));
}

/// Clips cleaner than this (loud speech over background, dB) are left alone.
const cleanEnoughDb = 25.0;

double _noiseDb(Float32List x) {
  final lv = _levels(_frameRms(x, sampleRateForCloning));
  return lv.floor <= 1e-6 ? 90 : 20 * math.log(lv.loud / lv.floor) / math.ln10;
}

/// Linear-phase windowed-sinc resampler. Low-passes below the lower of the
/// two Nyquist limits, so going from 48 kHz to 24 kHz does not alias.
Float32List resample(Float32List x, int from, int to) {
  if (from == to) return x;
  final ratio = to / from;
  final cutoff = math.min(1.0, ratio); // fraction of the input Nyquist
  const half = 16; // taps each side (at the lower rate)
  final width = half / cutoff;
  final outLen = (x.length * ratio).floor();
  final out = Float32List(outLen);
  for (var i = 0; i < outLen; i++) {
    final centre = i / ratio;
    final lo = (centre - width).ceil();
    final hi = (centre + width).floor();
    var acc = 0.0, norm = 0.0;
    for (var k = lo; k <= hi; k++) {
      final d = k - centre;
      final arg = math.pi * d * cutoff;
      final sinc = d == 0 ? 1.0 : math.sin(arg) / arg;
      final w = 0.5 + 0.5 * math.cos(math.pi * d / width); // Hann
      final c = sinc * w;
      norm += c;
      if (k >= 0 && k < x.length) acc += x[k] * c;
    }
    out[i] = norm == 0 ? 0 : acc / norm;
  }
  return out;
}

String hashSamples(Float32List x) {
  var h = 0xcbf29ce484222325;
  const prime = 0x100000001b3;
  for (final v in x) {
    final s = (v * 32768).round().clamp(-32768, 32767) & 0xFFFF;
    h = ((h ^ (s & 0xFF)) * prime);
    h = ((h ^ (s >> 8)) * prime);
  }
  return (h & 0xFFFFFFFFFFFF).toRadixString(16).padLeft(12, '0');
}

/// 16-bit mono PCM WAV bytes.
Uint8List encodeWav16(Float32List samples, int sampleRate) {
  final data = samples.length * 2;
  final b = ByteData(44 + data);
  void tag(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, 36 + data, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, sampleRate, Endian.little);
  b.setUint32(28, sampleRate * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  b.setUint32(40, data, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    b.setInt16(44 + i * 2,
        (samples[i] * 32768).round().clamp(-32768, 32767), Endian.little);
  }
  return b.buffer.asUint8List();
}
