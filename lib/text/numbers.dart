/// Numbers spelled out as words before the voice sees them. Left as digits,
/// the voices each guess differently: some read "1,234,567" as "1-234-5667"
/// or a jumble of pieces, and "£2,000" as "pound 2000 is a count".
/// Spelled out, every voice says the same, clear thing.
library;

const _ones = [
  'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine',
  'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen',
  'seventeen', 'eighteen', 'nineteen',
];
const _tens = [
  '', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety',
];
const _scales = ['', 'thousand', 'million', 'billion', 'trillion'];

/// 2000 → "two thousand", 1234567 → "one million two hundred and thirty
/// four thousand five hundred and sixty seven".
String numberWords(int n) {
  if (n < 0) return 'minus ${numberWords(-n)}';
  if (n < 20) return _ones[n];
  final groups = <String>[];
  var rest = n;
  for (var scale = 0; rest > 0; scale++) {
    final group = rest % 1000;
    rest ~/= 1000;
    if (group == 0) continue;
    // "one thousand and five": a last group under 100 after a larger one.
    final and = scale == 0 && group < 100 && n >= 1000;
    final words = _belowThousand(group);
    groups.insert(0, [if (and) 'and', words, if (scale > 0) _scales[scale]].join(' '));
  }
  return groups.join(' ');
}

String _belowThousand(int n) {
  final hundreds = n ~/ 100, rest = n % 100;
  final parts = <String>[
    if (hundreds > 0) '${_ones[hundreds]} hundred',
    if (hundreds > 0 && rest > 0) 'and',
    if (rest > 0 && rest < 20) _ones[rest],
    if (rest >= 20) rest % 10 == 0 ? _tens[rest ~/ 10] : '${_tens[rest ~/ 10]} ${_ones[rest % 10]}',
  ];
  return parts.join(' ');
}

/// 1349 → "thirteen forty nine", 1900 → "nineteen hundred", 1905 →
/// "nineteen oh five", 2005 → "two thousand and five".
String yearWords(int y) {
  if (y >= 2000 && y < 2010) return numberWords(y);
  final high = y ~/ 100, low = y % 100;
  if (low == 0) return '${numberWords(high)} hundred';
  return '${numberWords(high)} ${low < 10 ? 'oh ${_ones[low]}' : numberWords(low)}';
}

/// 1 → "first", 21 → "twenty first", 12 → "twelfth", 40 → "fortieth".
String ordinalWords(int n) {
  final words = numberWords(n).split(' ');
  const special = {
    'one': 'first', 'two': 'second', 'three': 'third', 'five': 'fifth',
    'eight': 'eighth', 'nine': 'ninth', 'twelve': 'twelfth',
  };
  final last = words.last;
  words[words.length - 1] = special[last] ??
      (last.endsWith('y') ? '${last.substring(0, last.length - 1)}ieth' : '${last}th');
  return words.join(' ');
}

int _int(String digits) => int.parse(digits.replaceAll(',', ''));

/// Digits spoken one by one, for decimals and numbers with leading zeros.
String _digits(String s) => [for (final c in s.split('')) _ones[int.parse(c)]].join(' ');

/// Spells out the numbers in [s] for speech.
String spellOutNumbers(String s) {
  const number = r'\d{1,3}(?:,\d{3})+|\d+';
  return s
      // Money: "£2,000" → "two thousand pounds", "$5.50" → "five dollars fifty".
      .replaceAllMapped(RegExp('([£\$€])\\s?($number)(?:\\.(\\d{2}))?(?!\\d)'), (m) {
        final amount = _int(m[2]!);
        final (one, many) = switch (m[1]) {
          '£' => ('pound', 'pounds'),
          '\$' => ('dollar', 'dollars'),
          _ => ('euro', 'euros'),
        };
        final cents = m[3] == null || m[3] == '00' ? '' : ' ${numberWords(int.parse(m[3]!))}';
        return '${numberWords(amount)} ${amount == 1 ? one : many}$cents';
      })
      // "50%" → "fifty percent".
      .replaceAllMapped(RegExp('($number)(?:\\.(\\d+))?\\s?%'), (m) {
        final point = m[2] == null ? '' : ' point ${_digits(m[2]!)}';
        return '${numberWords(_int(m[1]!))}$point percent';
      })
      // "10:30" → "ten thirty", "10:05" → "ten oh five", "10:00" → "ten o'clock".
      .replaceAllMapped(RegExp(r'\b(\d{1,2}):(\d{2})\b'), (m) {
        final h = int.parse(m[1]!), min = int.parse(m[2]!);
        if (h > 24 || min > 59) return m[0]!;
        if (min == 0) return '${numberWords(h)} o\'clock';
        return '${numberWords(h)} ${min < 10 ? 'oh ${_ones[min]}' : numberWords(min)}';
      })
      // "21st" → "twenty first".
      .replaceAllMapped(RegExp(r'\b(\d+)(?:st|nd|rd|th)\b'), (m) => ordinalWords(int.parse(m[1]!)))
      // "3.5" → "three point five".
      .replaceAllMapped(RegExp('\\b($number)\\.(\\d+)\\b'),
          (m) => '${numberWords(_int(m[1]!))} point ${_digits(m[2]!)}')
      // "5–10", "5-10" → "five to ten".
      .replaceAllMapped(RegExp(r'\b(\d+)\s?[-–]\s?(\d+)\b'),
          (m) => '${spellOutNumbers(m[1]!)} to ${spellOutNumbers(m[2]!)}')
      // Everything else: years read as years, the rest as amounts.
      .replaceAllMapped(RegExp('\\b($number)\\b'), (m) {
        final text = m[1]!;
        if (text.length > 1 && text.startsWith('0')) return _digits(text);
        if (text.replaceAll(',', '').length > 15) return _digits(text.replaceAll(',', ''));
        final n = _int(text);
        // A plain four-digit number from 1100 to 2099 is almost always a
        // year ("the year 1349"); one written with a comma is an amount.
        final year = !text.contains(',') && text.length == 4 && n >= 1100 && n < 2100;
        return year ? yearWords(n) : numberWords(n);
      });
}
