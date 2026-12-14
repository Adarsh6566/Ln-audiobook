/// Safety rails for cloned (Pocket) voices. Pure logic, unit-tested.
///
/// Measured on Windows (docs/voice-cloning.md): Pocket decides when to stop
/// from the text, and given a sentence with no closing punctuation it
/// sometimes never stops: "Hello world" came back as 1.8 s, 4.7 s and 37.7 s
/// (10 s of CPU) on three identical calls. With a full stop it was a steady
/// 0.7 s every time. Book text has plenty of unpunctuated lines (titles,
/// list items, "Chapter 3"), so every request is closed with a full stop and
/// the answer is cut if it is still absurdly long for the text.
///
/// A second measurement (test/clone_quality_test.dart, 2026-12-15): even a
/// closed sentence occasionally runs away ("No." once came back as 38.4 s of
/// babble in 4 tries) and a hard cut after 2.6 s turns that into garbled
/// speech that was then cached for good. So an output that hits the native
/// frame cap (or the plausible-length limit) or is silent is thrown away and
/// generated again; a cut is the last resort. The native `max_frames` cap
/// also bounds what a runaway costs: 2 s of work for a 5 character line
/// instead of 10 s of CPU (several times that on a phone).
library;

import 'dart:math' as math;
import 'dart:typed_data';

const _enders = '.!?…。';
const _closers = '"\'”’)]»';
const _weak = ',;:—–-';

/// [text] with a sentence-ending mark, so the model knows where to stop.
/// Trailing quotes and brackets are looked through (`"Go."` is finished);
/// a trailing comma or dash is replaced rather than followed.
String closeSentence(String text) {
  var t = text.trimRight();
  if (t.isEmpty) return t;
  var end = t.length;
  while (end > 0 && _closers.contains(t[end - 1])) {
    end--;
  }
  if (end == 0) return t;
  if (_enders.contains(t[end - 1])) return t;
  if (_weak.contains(t[end - 1])) {
    return '${t.substring(0, end - 1)}.${t.substring(end)}';
  }
  return '${t.substring(0, end)}.${t.substring(end)}';
}

/// The longest speech [text] can plausibly take: about 0.2 s a character
/// (a slow narrator is ~0.09) plus two seconds of slack for pauses.
double maxPlausibleSeconds(String text) => 2 + text.length * 0.2;

/// [samples] cut to what [text] can plausibly take, with a short fade-out
/// so the cut does not click. Returned as is when it is already short enough.
Float32List capRunaway(Float32List samples, int sampleRate, String text) {
  final limit = (maxPlausibleSeconds(text) * sampleRate).round();
  if (samples.length <= limit) return samples;
  final out = Float32List.fromList(Float32List.sublistView(samples, 0, limit));
  final fade = math.min(limit, sampleRate ~/ 20);
  for (var i = 0; i < fade; i++) {
    out[limit - 1 - i] *= i / fade;
  }
  return out;
}

/// Seconds of audio one Pocket frame becomes (measured: `max_frames: 80`
/// gave 6.02 s).
const pocketSecondsPerFrame = 0.075;

/// The longest believable audio for [text], used as the model's own cap.
/// Real speech measured 0.05 to 0.067 s a character (0.1 on a one word line
/// with its lead-in); this allows 0.12 plus 1.5 s, about twice as much.
double frameCapSeconds(String text) => 1.5 + text.length * 0.12;

/// `max_frames` for [text].
int frameCap(String text) =>
    (frameCapSeconds(text) / pocketSecondsPerFrame).ceil();

enum CloneVerdict {
  ok,

  /// Reached the cap: the model never found the end of the sentence.
  runaway,

  /// Nothing audible.
  silent,
}

/// Judges one generated line. [samples] must be what the model returned,
/// before any cutting.
CloneVerdict judgeCloneOutput(Float32List samples, int sampleRate, String text) {
  if (sampleRate <= 0 || samples.isEmpty) return CloneVerdict.silent;
  var peak = 0.0;
  for (final v in samples) {
    final a = v.abs();
    if (a > peak) peak = a;
  }
  if (peak < 0.02) return CloneVerdict.silent;
  final seconds = samples.length / sampleRate;
  if (seconds >= frameCapSeconds(text) * 0.95 || seconds > maxPlausibleSeconds(text)) {
    return CloneVerdict.runaway;
  }
  return CloneVerdict.ok;
}

/// Tries per line before the last answer is used (cut if it ran away).
const cloneAttempts = 3;

/// Bump when anything that changes how a cloned voice's audio is made
/// changes (frame cap, retries, loudness fitting). Cached cloned-voice audio
/// from before is then regenerated once; presets are unaffected.
const cloneAudioRevision = 2;

/// What a chapter's audio folder is stamped with (see
/// `ReaderController._checkVoiceDir`). A cloned voice's id already contains
/// the hash of its sample, so a different recording never reuses audio;
/// the revision adds the generation settings. Other voices: unchanged.
String audioKey(String voiceId, int sampleRate) => voiceId.startsWith('clone-')
    ? '$voiceId:$sampleRate:c$cloneAudioRevision'
    : '$voiceId:$sampleRate';
