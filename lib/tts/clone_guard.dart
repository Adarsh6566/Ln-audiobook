/// Safety rails for cloned (Pocket) voices. Pure logic, unit-tested.
///
/// Measured on Windows (docs/voice-cloning.md): Pocket decides when to stop
/// from the text, and given a sentence with no closing punctuation it
/// sometimes never stops: "Hello world" came back as 1.8 s, 4.7 s and 37.7 s
/// (10 s of CPU) on three identical calls. With a full stop it was a steady
/// 0.7 s every time. Book text has plenty of unpunctuated lines (titles,
/// list items, "Chapter 3"), so every request is closed with a full stop and
/// the answer is cut if it is still absurdly long for the text.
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
