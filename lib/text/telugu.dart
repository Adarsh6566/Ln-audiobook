/// Telugu text handling: spotting Telugu script, and spelling out the
/// numbers in it. Left as digits, a Telugu voice reads them letter by letter
/// or in English; spelled out in Telugu, it says them properly.
library;

/// The share (0 to 1) of [texts] that contain Telugu script: tells a Telugu
/// chapter from an English one, whatever voice is selected.
double teluguShare(Iterable<String> texts) {
  var total = 0, telugu = 0;
  for (final t in texts) {
    total++;
    if (hasTelugu(t)) telugu++;
  }
  return total == 0 ? 0 : telugu / total;
}

/// Whether [s] contains any Telugu script (U+0C00–U+0C7F).
bool hasTelugu(String s) => RegExp('[ఀ-౿]').hasMatch(s);

// Invisible and decorative characters the voice has no sound for: zero-width
// and direction marks, soft hyphens, emoji and other symbols. Fed to the
// model they can come out as clicks or a stray sound.
final _unspeakable = RegExp(r'[\p{Cf}\p{Co}\p{So}\p{Sk}]', unicode: true);
final _quotes = RegExp('[“”„‟‘’‚‛«»"]');
final _symbols = RegExp(r'[*#_~|\\/<>{}\[\]^=+•·◇◆●○■□▪►→←]');

/// Cleans a line of Telugu text before it is spoken: drops invisible and
/// symbol characters and quote marks, and squeezes runs of ! ? or dots.
String cleanTeluguForSpeech(String s) => s
    .replaceAll(_unspeakable, '')
    .replaceAll(_quotes, '')
    .replaceAll(_symbols, ' ')
    .replaceAll(RegExp(r'!{2,}'), '!')
    .replaceAll(RegExp(r'\?{2,}'), '?')
    .replaceAll(RegExp(r'[.…]{4,}'), '...')
    .replaceAll(RegExp(r'[ \t]+'), ' ')
    .trim();

const _ones = [
  'సున్నా', 'ఒకటి', 'రెండు', 'మూడు', 'నాలుగు', 'ఐదు', 'ఆరు', 'ఏడు', 'ఎనిమిది',
  'తొమ్మిది', 'పది', 'పదకొండు', 'పన్నెండు', 'పదమూడు', 'పద్నాలుగు', 'పదిహేను',
  'పదహారు', 'పదిహేడు', 'పద్దెనిమిది', 'పంతొమ్మిది',
];
const _tens = [
  '', '', 'ఇరవై', 'ముప్పై', 'నలభై', 'యాభై', 'అరవై', 'డెబ్బై', 'ఎనభై', 'తొంభై',
];

/// 25 → "ఇరవై ఐదు", 100 → "వంద", 2000 → "రెండు వేలు", 150000 →
/// "లక్ష యాభై వేలు" (Telugu counts in thousands, lakhs and crores).
String teluguNumberWords(int n) {
  if (n < 0) return 'మైనస్ ${teluguNumberWords(-n)}';
  if (n < 20) return _ones[n];
  if (n < 100) {
    final r = n % 10;
    return r == 0 ? _tens[n ~/ 10] : '${_tens[n ~/ 10]} ${_ones[r]}';
  }
  // Each unit has a singular ("వంద", "వెయ్యి", "లక్ష", "కోటి"), a plural
  // ("వందలు") and a form used before more words ("వందల", "నూట").
  String scaled(int unit, String one, String oneBefore, String plural,
      String pluralBefore) {
    final head = n ~/ unit, rest = n % unit;
    if (head == 1) {
      return rest == 0 ? one : '$oneBefore ${teluguNumberWords(rest)}';
    }
    final h = teluguNumberWords(head);
    return rest == 0 ? '$h $plural' : '$h $pluralBefore ${teluguNumberWords(rest)}';
  }

  if (n < 1000) return scaled(100, 'వంద', 'నూట', 'వందలు', 'వందల');
  if (n < 100000) return scaled(1000, 'వెయ్యి', 'వెయ్యి', 'వేలు', 'వేల');
  if (n < 10000000) return scaled(100000, 'లక్ష', 'లక్ష', 'లక్షలు', 'లక్షల');
  return scaled(10000000, 'కోటి', 'కోటి', 'కోట్లు', 'కోట్ల');
}

String _digitsOnly(String s) => [
      for (final c in s.split('')) _ones[int.parse(c)],
    ].join(' ');

/// Telugu digits (౦–౯) to ASCII ones.
String _asciiDigits(String s) => s.replaceAllMapped(
    RegExp('[౦-౯]'), (m) => '${m[0]!.codeUnitAt(0) - 0x0C66}');

const _number = r'\d{1,3}(?:,\d{3})+|\d+';

/// Spells out the numbers in [s] in Telugu: "25" → "ఇరవై ఐదు", "3.5" →
/// "మూడు పాయింట్ ఐదు", "50%" → "యాభై శాతం", "₹500" → "ఐదు వందలు రూపాయలు".
String spellOutTeluguNumbers(String s) {
  int toInt(String d) => int.parse(d.replaceAll(',', ''));
  String whole(String d) {
    final plain = d.replaceAll(',', '');
    if ((plain.length > 1 && plain.startsWith('0')) || plain.length > 15) {
      return _digitsOnly(plain);
    }
    return teluguNumberWords(toInt(d));
  }

  return _asciiDigits(s)
      .replaceAllMapped(RegExp(r'₹\s?(' + _number + r')(?:\.(\d{1,2}))?(?!\d)'),
          (m) {
        final paise = m[2] == null || int.parse(m[2]!) == 0
            ? ''
            : ' ${teluguNumberWords(int.parse(m[2]!.padRight(2, '0')))} పైసలు';
        return '${whole(m[1]!)} రూపాయలు$paise';
      })
      .replaceAllMapped(RegExp(r'(' + _number + r')(?:\.(\d+))?\s?%'), (m) {
        final point = m[2] == null ? '' : ' పాయింట్ ${_digitsOnly(m[2]!)}';
        return '${whole(m[1]!)}$point శాతం';
      })
      .replaceAllMapped(RegExp(r'\b(' + _number + r')\.(\d+)\b'),
          (m) => '${whole(m[1]!)} పాయింట్ ${_digitsOnly(m[2]!)}')
      .replaceAllMapped(
          RegExp(r'\b(' + _number + r')\b'), (m) => whole(m[1]!));
}
