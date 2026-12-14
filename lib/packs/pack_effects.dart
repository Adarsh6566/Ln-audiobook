/// What enabled packs do to speech, kept free of IO so it is easy to test.
/// Skip rules only ever produce mute spans over the untouched display text
/// (Section 10.3 rule 7): there is no function here that returns altered or
/// shortened display text.
library;

import 'schemas.dart';

class MuteSpan {
  const MuteSpan(this.start, this.end);

  /// Half-open range into the text that was searched.
  final int start, end;
}

/// Finds case-insensitive occurrences of [phrases] in [plain] and returns
/// merged, sorted spans. [plain] itself is never modified; callers keep
/// showing all of it and just skip synthesising the spans.
List<MuteSpan> findMuteSpans(String plain, Iterable<String> phrases) {
  final hay = plain.toLowerCase();
  // toLowerCase can change length for a few characters; fall back to an
  // exact-case search then so offsets stay valid against [plain].
  final text = hay.length == plain.length ? hay : plain;
  final spans = <MuteSpan>[];
  for (final raw in phrases) {
    final needle = (text == hay ? raw.toLowerCase() : raw);
    if (needle.isEmpty) continue;
    var from = 0;
    while (true) {
      final i = text.indexOf(needle, from);
      if (i < 0) break;
      spans.add(MuteSpan(i, i + needle.length));
      from = i + needle.length;
    }
  }
  spans.sort((a, b) => a.start.compareTo(b.start));
  final merged = <MuteSpan>[];
  for (final s in spans) {
    if (merged.isNotEmpty && s.start <= merged.last.end) {
      final last = merged.removeLast();
      merged.add(MuteSpan(last.start, s.end > last.end ? s.end : last.end));
    } else {
      merged.add(s);
    }
  }
  return merged;
}

/// Merges pronunciation packs given in priority order (first wins).
Map<String, String> mergePronunciations(Iterable<PronunciationPayload> packs) {
  final out = <String, String>{};
  for (final p in packs) {
    for (final e in p.entries) {
      out.putIfAbsent(e.word.toLowerCase(), () => e.say);
    }
  }
  return out;
}
