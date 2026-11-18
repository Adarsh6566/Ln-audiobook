/// Cuts the text extracted from one web page into chapters, and strips the
/// noise that extraction picks up (page numbers, the site's name, "share"
/// buttons). Pure text in, text out, so it is easy to test.
///
/// A chapter starts at a heading such as "Chapter 5", "Part II",
/// "Prologue" or Telugu "అధ్యాయం 3". When the page has a table of contents
/// (links to places on the same page), its titles decide the cut points
/// instead, since they are the author's own list.
library;

class SplitChapter {
  final String title;
  final List<String> paragraphs;

  const SplitChapter(this.title, this.paragraphs);
}

// ── Noise ──────────────────────────────────────────────────────────────

final _pageNumber = RegExp(
    r'^(?:(?:page|pg\.?|p\.?|పేజీ)\s*)?\d{1,4}(?:\s*(?:/|of)\s*\d{1,4})?$|'
    r'^[-–—\s]*\d{1,4}[-–—\s]*$',
    caseSensitive: false);

final _chromeLine = RegExp(
    r'^(?:share(?:\s+this)?|tweet|like|advertisement|ads?|sponsored|'
    r'skip to (?:main )?content|back to top|scroll to top|read more|'
    r'loading\.*|table of contents|contents|menu|'
    r'(?:<<|‹|«|←)?\s*(?:previous|prev|next)(?:\s+(?:chapter|page|part))?'
    r'\s*(?:>>|›|»|→)?)$',
    caseSensitive: false);

final _copyrightLine = RegExp(
    r'^(?:©|\(c\)|copyright\b|all rights reserved)', caseSensitive: false);

final _bareDomain = RegExp(
    r'^(?:https?://)?(?:www\.)?[\w-]+(?:\.[\w-]+)*\.[a-z]{2,}(?:/\S*)?$',
    caseSensitive: false);

final _nonWord = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

/// Lowercase letters and digits only, single-spaced: for comparing titles.
String _norm(String s) =>
    s.toLowerCase().replaceAll(_nonWord, ' ').trim();

/// Removes lines that are not story: page numbers ("34", "Page 34 of 200"),
/// the site's name or address, copyright lines, "Share" / "Next chapter"
/// buttons, and short header lines that repeat down the page. Headings are
/// never removed. [siteNames] are names to drop wherever they stand alone.
List<String> cleanNoise(List<String> paragraphs,
    {Set<String> siteNames = const {}}) {
  final sites = {
    for (final n in siteNames)
      if (_norm(n).length >= 3) _norm(n),
  };

  // Short lines with no closing punctuation that keep coming back are page
  // headers or footers ("MOTHER OF LEARNING"), not prose.
  final seen = <String, int>{};
  for (final p in paragraphs) {
    if (_looksLikeRunningHeader(p)) {
      seen.update(_norm(p), (n) => n + 1, ifAbsent: () => 1);
    }
  }

  return [
    for (final p in paragraphs)
      if (isChapterHeading(p) || !_isNoise(p, sites, seen)) p,
  ];
}

bool _looksLikeRunningHeader(String p) =>
    p.length <= 60 &&
    p.split(RegExp(r'\s+')).length <= 8 &&
    !RegExp(r'''[.!?…"”’।]$''').hasMatch(p);

bool _isNoise(String p, Set<String> sites, Map<String, int> seen) {
  final t = p.trim();
  if (t.isEmpty) return true;
  if (_pageNumber.hasMatch(t) || _chromeLine.hasMatch(t)) return true;
  if (t.length <= 160 && _copyrightLine.hasMatch(t)) return true;
  if (_bareDomain.hasMatch(t)) return true;
  if (sites.contains(_norm(t))) return true;
  return _looksLikeRunningHeader(t) && (seen[_norm(t)] ?? 0) >= 4;
}

// ── Headings ───────────────────────────────────────────────────────────

const _numberWords =
    'one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|'
    'thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|'
    'thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|first|second|'
    'third|fourth|fifth|sixth|seventh|eighth|ninth|tenth';

final _englishHeading = RegExp(
    r'^(?:chapter|ch\.?|episode|ep\.?|part|book|volume|vol\.?|section|act)\s+'
    r'(?:(?<num>\d+)|(?<roman>[ivxlcdm]+)|'
    '(?<word>(?:$_numberWords)(?:[\\s-](?:$_numberWords))*))'
    r'(?<rest>.*)$',
    caseSensitive: false);

final _namedHeading = RegExp(
    r'^(?:prologue|epilogue|interlude|foreword|preface|afterword|introduction|'
    r'appendix|side story|extra|bonus chapter|final chapter)\b',
    caseSensitive: false);

const _teluguKeyword =
    'అధ్యాయం|అధ్యాయము|ప్రకరణం|ప్రకరణము|పర్వం|పర్వము|భాగం|భాగము|కాండ|కాండము|'
    'సర్గ|ఖండం|ఖండము|ఘట్టం';

final _teluguHeadingA =
    RegExp('^(?:$_teluguKeyword)' r'\s*[-:.]?\s*(?:\d+|[౦-౯]+)');
final _teluguHeadingB =
    RegExp(r'^(?:\d+|[౦-౯]+)\s*(?:వ|వ\.)?\s*' '(?:$_teluguKeyword)');
final _teluguOrdinal = RegExp(
    '^(?:మొదటి|రెండవ|మూడవ|నాల్గవ|నాలుగవ|ఐదవ|ఆరవ|ఏడవ|ఎనిమిదవ|తొమ్మిదవ|పదవ)'
    r'\s*' '(?:$_teluguKeyword)');
final _teluguNamed = RegExp('^(?:ముందుమాట|ఉపోద్ఘాతం|ప్రస్తావన|ఎపిలోగ్|ప్రోలోగ్)');

/// Whether [text] is a chapter heading: a short line that starts with
/// "Chapter 7", "Part II", "Prologue", "అధ్యాయం 3" and the like.
bool isChapterHeading(String text) {
  final t = text.trim();
  if (t.isEmpty || t.length > 100) return false;
  if (t.split(RegExp(r'\s+')).length > 12) return false;

  final m = _englishHeading.firstMatch(t);
  if (m != null) {
    // A roman numeral must be written in capitals ("Part did it" is not one).
    final roman = m.namedGroup('roman');
    if (roman != null && roman != roman.toUpperCase()) return false;
    // "Chapter 3 was the hardest." continues as a sentence; a heading goes on
    // with a separator or a capitalised title.
    final rest = m.namedGroup('rest')!.trim();
    if (rest.isEmpty || RegExp(r'^[-:.–—)]').hasMatch(rest)) return true;
    return !RegExp(r'^[a-z]').hasMatch(rest) &&
        !RegExp(r'[.!?]$').hasMatch(rest);
  }
  if (_namedHeading.hasMatch(t)) {
    return t.split(RegExp(r'\s+')).length <= 6 && !RegExp(r'[.!?]$').hasMatch(t);
  }
  return _teluguHeadingA.hasMatch(t) ||
      _teluguHeadingB.hasMatch(t) ||
      _teluguOrdinal.hasMatch(t) ||
      _teluguNamed.hasMatch(t);
}

// ── Splitting ──────────────────────────────────────────────────────────

final _tocLabelNoise = RegExp(
    r'^(?:\[?\d{1,3}\]?|[↑↓←→^*†‡]+|top|back(?: to top)?|skip.*|home|menu|'
    r'contents|table of contents|next|prev(?:ious)?|share|comments?)$',
    caseSensitive: false);

/// Cuts [paragraphs] into chapters. [toc] is the page's own list of section
/// titles, if it has one (labels of links to places on the same page).
/// Returns an empty list when the text has fewer than two chapters.
/// Text before the first chapter is kept (as [introTitle]) only if it is
/// long enough to be real content, not a title block or contents list.
List<SplitChapter> splitIntoChapters(List<String> paragraphs,
    {List<String> toc = const [], String introTitle = 'Introduction'}) {
  final titles = <String>[];
  for (final label in toc) {
    final l = label.trim();
    if (l.length < 2 || l.length > 150 || _tocLabelNoise.hasMatch(l)) continue;
    if (titles.isNotEmpty && _norm(titles.last) == _norm(l)) continue;
    titles.add(l);
  }

  return _splitByToc(paragraphs, titles, introTitle) ??
      _splitByHeadings(paragraphs, titles, introTitle) ??
      const [];
}

List<SplitChapter>? _splitByToc(
    List<String> paragraphs, List<String> titles, String introTitle) {
  if (titles.length < 2) return null;

  // Walk backwards so that, when the list of titles also appears as text
  // at the top of the page, the chapter's own heading is the one found.
  final at = List<int?>.filled(titles.length, null);
  var limit = paragraphs.length;
  for (var t = titles.length - 1; t >= 0; t--) {
    for (var i = limit - 1; i >= 0; i--) {
      if (_isTitleLine(paragraphs[i], titles[t])) {
        at[t] = i;
        limit = i;
        break;
      }
    }
  }
  final found = [for (var t = 0; t < titles.length; t++) if (at[t] != null) t];
  if (found.length < 2 || found.length < titles.length * 0.5) return null;

  final tocNorms = {for (final t in titles) _norm(t)};
  final chapters = <SplitChapter>[];
  final first = at[found.first]!;
  final lead = [
    for (final p in paragraphs.sublist(0, first))
      if (!tocNorms.contains(_norm(p)) && !_chromeLine.hasMatch(p.trim())) p,
  ];
  if (_words(lead) >= _minIntroWords) chapters.add(SplitChapter(introTitle, lead));

  for (var k = 0; k < found.length; k++) {
    final start = at[found[k]]! + 1;
    final end = k + 1 < found.length ? at[found[k + 1]]! : paragraphs.length;
    final body = paragraphs.sublist(start, end);
    if (body.isEmpty) continue;
    chapters.add(SplitChapter(titles[found[k]], body));
  }
  return chapters.length >= 2 ? chapters : null;
}

List<SplitChapter>? _splitByHeadings(
    List<String> paragraphs, List<String> toc, String introTitle) {
  final heads = [
    for (var i = 0; i < paragraphs.length; i++)
      if (isChapterHeading(paragraphs[i])) i,
  ];
  if (heads.length < 2) return null;

  final chapters = <SplitChapter>[];
  final lead = paragraphs.sublist(0, heads.first);
  if (_words(lead) >= _minIntroWords) chapters.add(SplitChapter(introTitle, lead));

  // Headings with nothing under them are either a contents list (several in
  // a row: dropped) or a part title over a chapter title (one or two: they
  // join the next heading, "Part One: Chapter 1").
  final pending = <String>[];
  for (var k = 0; k < heads.length; k++) {
    final end = k + 1 < heads.length ? heads[k + 1] : paragraphs.length;
    final body = paragraphs.sublist(heads[k] + 1, end);
    final title = paragraphs[heads[k]].trim();
    if (body.isEmpty) {
      pending.add(title);
      continue;
    }
    final joined = pending.length <= 2 ? [...pending, title] : [title];
    pending.clear();
    chapters.add(SplitChapter(joined.join(': '), body));
  }
  return chapters.length >= 2 ? chapters : null;
}

const _minIntroWords = 60;

int _words(List<String> ps) =>
    ps.fold(0, (n, p) => n + p.trim().split(RegExp(r'\s+')).length);

/// Whether [line] is [title] as a heading: the same words, or a short line
/// that is the start of the title ("Chapter 1" for "Chapter 1: The Door").
bool _isTitleLine(String line, String title) {
  if (line.length > 160) return false;
  final a = _norm(line), b = _norm(title);
  if (a.isEmpty || b.isEmpty) return false;
  if (a == b) return true;
  if (a.length >= 4 && b.startsWith('$a ') && a.split(' ').length <= 8) {
    return true;
  }
  return b.length >= 4 && a.startsWith('$b ') && a.split(' ').length <= 12;
}
