/// Splits chapter text into the units the voice reads: paragraphs of
/// sentences. Reading sentence by sentence is what lets the player put
/// natural pauses between them and resume at an exact spot.
library;

import 'numbers.dart';
import 'telugu.dart';

/// One paragraph as the narrator should read it.
class Paragraph {
  final List<String> sentences;

  /// A scene-break line such as `* * *`; read as a long pause, not as text.
  final bool isSceneBreak;

  const Paragraph(this.sentences, {this.isSceneBreak = false});
}

// Words whose trailing period does not end a sentence.
const _abbreviations = {
  'mr', 'mrs', 'ms', 'dr', 'prof', 'st', 'jr', 'sr', 'mt', 'vs', 'etc',
  'e.g', 'i.e', 'approx', 'lt', 'col', 'gen', 'capt', 'sgt', 'rev', 'hon',
};

// Abbreviations only when a number follows ("No. 5", "Vol. 2"); otherwise
// "He said no." must still end the sentence.
const _numberAbbreviations = {'no', 'vol', 'ch', 'fig', 'pg', 'p'};

// Lines that are only decoration: ***, * * *, ---, ~~~, ◇◇◇, ===, ###.
final _sceneBreak = RegExp(r'^[\s*\-_~=#◇◆•·○●]{3,}$');

// End punctuation, optional closing quotes/brackets, then whitespace.
// "।" and "॥" are the danda marks some Indic texts end sentences with.
final _boundary = RegExp(r'''([.!?…।॥]+["'”’»)\]]*)\s+''');

// Sentences longer than this are split again at ; : — or , so the model
// never gets a run-on it has to rush through.
const _maxSentenceChars = 300;

List<Paragraph> splitIntoParagraphs(String text) {
  final paragraphs = <Paragraph>[];
  for (final rawLine in text.replaceAll('\r\n', '\n').split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    if (_sceneBreak.hasMatch(line)) {
      paragraphs.add(const Paragraph([], isSceneBreak: true));
      continue;
    }
    final sentences = splitSentences(normalizeForSpeech(line));
    if (sentences.isNotEmpty) paragraphs.add(Paragraph(sentences));
  }
  return paragraphs;
}

List<String> splitSentences(String text) {
  final sentences = <String>[];
  var start = 0;
  for (final m in _boundary.allMatches(text)) {
    final end = m.start + m.group(1)!.length;
    if (_endsWithAbbreviation(text.substring(start, end), text, m.end)) {
      continue;
    }
    if (!_startsNewSentence(text, m.end)) continue;
    _addSentence(sentences, text.substring(start, end));
    start = m.end;
  }
  _addSentence(sentences, text.substring(start));
  return sentences;
}

/// Light fixes for things a voice model reads badly. Kept deliberately small;
/// anything bigger belongs in a per-source cleanup step.
String normalizeForSpeech(String s) {
  if (hasTelugu(s)) s = cleanTeluguForSpeech(s);
  return s
      .replaceAllMapped(RegExp(r'\bCh\.\s*(\d+)', caseSensitive: false),
          (m) => 'Chapter ${m[1]}')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

// ── Speaking short sentences ───────────────────────────────────────────

/// One stretch the voice speaks in a single go: usually one sentence, but a
/// one- or two-word sentence ("Boom!", "Ahh!", "Get out!") is spoken with a
/// neighbour. Voice models garble those on their own (a buzz, a squeal or a
/// long drone); with a few words of context they say them properly.
class SpeechUnit {
  /// What the voice is given.
  final String text;

  /// The (paragraph, sentence) positions it covers, in reading order.
  final List<(int, int)> sentences;

  const SpeechUnit(this.text, this.sentences);
}

/// Sentences with this few words are never spoken alone.
bool isShortSentence(String s) =>
    RegExp(r"[\p{L}\p{M}\p{N}]+(?:['’][\p{L}\p{M}]+)*", unicode: true)
        .allMatches(s)
        .length <=
    2;

/// Groups [paragraphs] into what the voice speaks. A short sentence joins
/// the sentence after it, or at the end of a paragraph the one before; a
/// paragraph of nothing but short sentences joins the next paragraph. With
/// [titleFirst], the first paragraph (a chapter heading) stands alone.
List<SpeechUnit> speechUnits(List<Paragraph> paragraphs, {bool titleFirst = false}) {
  final groups = <List<(int, int)>>[];
  List<(int, int)>? pending; // short sentences waiting for a neighbour

  // [pending] has nothing after it to join: it joins what came before.
  void settle() {
    final p = pending;
    pending = null;
    if (p == null) return;
    final afterTitle = titleFirst && groups.isNotEmpty && groups.last.first.$1 == 0;
    if (groups.isEmpty || afterTitle) {
      groups.add(p);
    } else {
      groups.last.addAll(p);
    }
  }

  for (final (pi, para) in paragraphs.indexed) {
    if (para.isSceneBreak) {
      settle();
      continue;
    }
    final title = titleFirst && pi == 0;
    for (final (si, sentence) in para.sentences.indexed) {
      final short = !title && isShortSentence(sentence);
      final open = pending;
      if (open != null) {
        open.add((pi, si));
        if (!short) {
          groups.add(open);
          pending = null;
        }
      } else if (short) {
        pending = [(pi, si)];
      } else {
        groups.add([(pi, si)]);
      }
    }
    // Ends in short sentences: they join this paragraph's last sentence.
    // A paragraph that is all short ones carries on into the next.
    if (pending != null && groups.isNotEmpty && groups.last.last.$1 == pi) {
      groups.last.addAll(pending!);
      pending = null;
    }
  }
  settle();
  return [
    for (final g in groups)
      SpeechUnit(
          joinForSpeech([for (final (pi, si) in g) paragraphs[pi].sentences[si]]), g),
  ];
}

/// The text the voice is given for [sentences]. The models cut their input
/// at . ! ? themselves, which would leave "Boom!" alone again, so a short
/// piece is joined to its neighbour with a comma instead — also inside a
/// sentence, as in '"Ahh!" he screamed.':
/// "Boom! The door gave way." → "Boom, The door gave way."
String joinForSpeech(List<String> sentences) {
  final parts = [
    for (final s in sentences) ..._clauses(_spellOut(s)),
  ];
  final out = StringBuffer();
  for (final (i, part) in parts.indexed) {
    var s = part;
    final short = isShortSentence(s);
    if (i < parts.length - 1) {
      if (short || isShortSentence(parts[i + 1])) s = _endWithComma(s);
    } else if (short && parts.length > 1) {
      // "…, Boom!" said calmly: an exclamation this short makes some
      // voices squeal.
      s = s.replaceFirst(RegExp(r'''!+(?=["'”’»)\]]*$)'''), '.');
    }
    if (i > 0) out.write(' ');
    out.write(s);
  }
  return out.toString();
}

/// Digits as words, in the language of the sentence.
String _spellOut(String s) => hasTelugu(s)
    ? spellOutTeluguNumbers(s)
    : spellOutNumbers(spellOutAbbreviations(s));

/// Abbreviations as the voice should hear them. The voice models cut their
/// input at every period, so "Mr. Fool nodded." reached them as "Mr." and
/// "Fool nodded." — two fragments, one of them a lone word they garble
/// (a warble, or a drone of several seconds). Spelled out, no period is
/// left to cut at: "Mister Fool nodded." Single initials lose their period
/// the same way ("J. K. Rowling" → "J K Rowling"). Only abbreviations
/// followed by more text change; one ending the sentence keeps its period.
String spellOutAbbreviations(String s) => s
    .replaceAllMapped(_titleAbbreviation, (m) {
      final word = m[1]!;
      if (word == 'St' || word == 'ST') {
        // "St. George" is a saint, "Baker St. was quiet" a street.
        return RegExp(r'^\s+\p{Lu}', unicode: true).hasMatch(s.substring(m.end))
            ? 'Saint'
            : 'Street';
      }
      return _spokenTitles[word.toLowerCase()]!;
    })
    .replaceAllMapped(_numberAbbreviation,
        (m) => '${_spokenNumberWords[m[1]!.toLowerCase()]!} ')
    .replaceAllMapped(RegExp(r'\b([eE])\.g\.(?=\s)'), (_) => 'for example')
    .replaceAllMapped(RegExp(r'\b([iI])\.e\.(?=\s)'), (_) => 'that is')
    .replaceAllMapped(RegExp(r'\b([A-Z])\.(?=\s+[A-Z])'), (m) => m[1]!);

const _spokenTitles = {
  'mr': 'Mister', 'mrs': 'Missus', 'ms': 'Miz', 'dr': 'Doctor',
  'prof': 'Professor', 'mt': 'Mount', 'lt': 'Lieutenant', 'col': 'Colonel',
  'gen': 'General', 'capt': 'Captain', 'sgt': 'Sergeant', 'rev': 'Reverend',
  'hon': 'Honorable', 'jr': 'Junior', 'sr': 'Senior', 'vs': 'versus',
  'etc': 'et cetera', 'approx': 'approximately', 'st': 'Saint',
};

final _titleAbbreviation = RegExp(
    r'\b(' +
        [for (final a in _spokenTitles.keys) '$a|${a[0].toUpperCase()}${a.substring(1)}|${a.toUpperCase()}']
            .join('|') +
        r')\.(?=\s)');

const _spokenNumberWords = {
  'no': 'number', 'vol': 'volume', 'fig': 'figure', 'pg': 'page', 'p': 'page',
};

// "No. 17", "Vol. 2": only before a number ("He said no." is a word).
final _numberAbbreviation =
    RegExp(r'\b(No|no|NO|Vol|vol|VOL|Fig|fig|pg|p)\.\s*(?=\d)');

/// Splits at every . ! ? … followed by a space, whatever comes next
/// (unlike [splitSentences], which keeps '"Ahh!" he said' together).
List<String> _clauses(String text) {
  final out = <String>[];
  var start = 0;
  for (final m in _boundary.allMatches(text)) {
    final end = m.start + m.group(1)!.length;
    if (_endsWithAbbreviation(text.substring(start, end), text, m.end)) continue;
    out.add(text.substring(start, end).trim());
    start = m.end;
  }
  final rest = text.substring(start).trim();
  if (rest.isNotEmpty) out.add(rest);
  return out;
}

/// "Ahh!" → "Ahh,", '"Ahh!"' → '"Ahh,"', "Ugh..." → "Ugh,".
String _endWithComma(String s) {
  final m = RegExp(r'''[.!?…।॥]+(["'”’»)\]]*)$''').firstMatch(s);
  return m == null ? s : '${s.substring(0, m.start)},${m[1]}';
}

bool _endsWithAbbreviation(String chunk, String text, int next) {
  final m = RegExp(r'(\S+)\.$').firstMatch(chunk.trimRight());
  if (m == null) return false;
  final word = m.group(1)!.replaceAll(RegExp(r'''^["'“‘(]+'''), '');
  // Single initials ("J. K. Rowling") are not sentence ends either.
  if (RegExp(r'^[A-Z]$').hasMatch(word)) return true;
  final lower = word.toLowerCase();
  if (_abbreviations.contains(lower)) return true;
  final digitFollows = next < text.length && RegExp(r'\d').hasMatch(text[next]);
  return digitFollows && _numberAbbreviations.contains(lower);
}

bool _startsNewSentence(String text, int index) {
  if (index >= text.length) return true;
  // A lowercase continuation ("he said... and then") is the same sentence.
  return !RegExp(r'[a-z]').hasMatch(text[index]);
}

void _addSentence(List<String> out, String sentence) {
  final s = sentence.trim();
  if (s.isEmpty) return;
  if (s.length <= _maxSentenceChars) {
    out.add(s);
    return;
  }
  final cut = _bestCut(s);
  _addSentence(out, s.substring(0, cut));
  _addSentence(out, s.substring(cut));
}

int _bestCut(String s) {
  final half = s.length ~/ 2;
  for (final mark in [';', ':', '—', ',']) {
    // Prefer the mark closest to the middle so both halves stay readable.
    var best = -1;
    for (var i = s.indexOf(mark); i != -1; i = s.indexOf(mark, i + 1)) {
      if (best == -1 || (i - half).abs() < (best - half).abs()) best = i;
    }
    if (best > 20 && best < s.length - 20) return best + 1;
  }
  final space = s.indexOf(' ', half);
  return space == -1 ? half : space + 1;
}
