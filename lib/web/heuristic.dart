/// Free, offline guess at where the story is on a page. Used on its own when
/// no AI key is set, and as the starting hint handed to the AI otherwise.
library;

import 'package:html/dom.dart';

import 'page_blocks.dart';

class ContentGuess {
  final Element container;

  /// Inclusive block index range of the story text.
  final int start;
  final int end;

  const ContentGuess(this.container, this.start, this.end);
}

/// Picks the element holding the most non-link text, Readability-style:
/// every block credits its container fully and the containers above it with
/// decaying weight, so a story split over many `<p>`s wins over a sidebar.
ContentGuess? guessContent(PageBlocks page) {
  final scores = <Element, double>{};
  for (final block in page.blocks) {
    final words = block.text.length - block.linkChars;
    if (words < 25 || block.linkDensity > 0.5) continue;
    var weight = 1.0;
    Element? el = _containerOf(block);
    for (var depth = 0; el != null && depth < 3; depth++) {
      scores[el] = (scores[el] ?? 0) + words * weight;
      weight /= 2;
      el = el.parent;
    }
  }
  if (scores.isEmpty) return null;
  final best =
      scores.entries.reduce((a, b) => a.value >= b.value ? a : b).key;

  final inside = page.blocksWithin(best);
  if (inside.isEmpty) return null;
  // Trim navigation-looking blocks off both ends of the container.
  var start = 0, end = inside.length - 1;
  while (start < end && _looksLikeChrome(inside[start])) {
    start++;
  }
  while (end > start && _looksLikeChrome(inside[end])) {
    end--;
  }
  return ContentGuess(best, inside[start].index, inside[end].index);
}

/// For a `<p>` the container is its parent; loose text belongs to its owner.
Element? _containerOf(Block b) =>
    b.tag == 'text' ? b.owner : (b.owner.parent ?? b.owner);

final _chromeText = RegExp(
  r'^(previous|prev|next|index|table of contents|toc|chapter list|home|'
  r'report|share|comments?|bookmark|follow|favorite|rate|rating|'
  r'support|patreon|ko-?fi|discord|advertisement|ads?|sponsored)\b',
  caseSensitive: false,
);

bool _looksLikeChrome(Block b) =>
    b.linkDensity > 0.5 || (b.text.length < 60 && _chromeText.hasMatch(b.text));

final _nextPattern = RegExp(
    r'^\s*(next(\s+chapter|\s+part|\s+episode)?|next\s*[>›»→]+|[>›»→]+|'
    r'next\s+chapter\s*[>›»→]*)\s*$',
    caseSensitive: false);
final _prevPattern = RegExp(
    r'^\s*(prev(ious)?(\s+chapter|\s+part|\s+episode)?|[<‹«←]+\s*prev(ious)?'
    r'(\s+chapter)?|[<‹«←]+)\s*$',
    caseSensitive: false);

Uri? findNextLink(PageBlocks page) => _findLink(page, next: true);
Uri? findPrevLink(PageBlocks page) => _findLink(page, next: false);

Uri? _findLink(PageBlocks page, {required bool next}) {
  final rel = next ? 'next' : 'prev';
  final pattern = next ? _nextPattern : _prevPattern;
  for (final link in page.links) {
    if ((link.element.attributes['rel'] ?? '').split(' ').contains(rel)) {
      return link.url;
    }
  }
  for (final link in page.links) {
    // Test text, title and aria-label each on their own.
    if (link.labels.any((l) => l.isNotEmpty && pattern.hasMatch(l))) {
      if (link.url.removeFragment() != page.url.removeFragment()) {
        return link.url;
      }
    }
  }
  return null;
}

final _chapterHeading = RegExp(
    r'^(chapter|ch\.?|episode|ep\.?|part|book|volume|vol\.?|prologue|epilogue|'
    r'interlude|side story|extra)\b',
    caseSensitive: false);

/// The chapter's title. Headings are scored: matching the browser tab title
/// is the strongest signal (sidebars have headings too), then being an h1,
/// then sitting close to where the story starts.
String guessTitle(PageBlocks page, ContentGuess? guess) {
  final tabTitle = page.documentTitle.toLowerCase();
  final storyStart = guess?.start ?? 0;
  String? best;
  var bestScore = double.negativeInfinity;
  for (final b in page.blocks) {
    if (!RegExp(r'^h[1-4]$').hasMatch(b.tag) || b.text.length > 150) continue;
    final text = b.text.toLowerCase();
    var score = 0.0;
    if (tabTitle.isNotEmpty && tabTitle.contains(text)) score += 3;
    if (b.tag == 'h1') score += 2;
    if (_chapterHeading.hasMatch(b.text)) score += 2;
    score -= (b.index - storyStart).abs() / 10;
    if (score > bestScore) {
      bestScore = score;
      best = b.text;
    }
  }
  if (best != null && bestScore > 0) return best;

  // Many stories open with their own "Chapter 1 - ..." line.
  if (guess != null) {
    final first = page.blocks[guess.start].text;
    if (first.length < 100 && _chapterHeading.hasMatch(first)) return first;
  }
  // "Chapter 1 - Novel | Site": the chapter part if one is marked as such,
  // else everything before the site name.
  final title = page.documentTitle;
  final parts = title.split(RegExp(r'\s+[-|–—]\s+'));
  for (final part in parts) {
    if (_chapterHeading.hasMatch(part.trim())) return part.trim();
  }
  final cut = RegExp(r'\s+[-|–—]\s+[^-|–—]+$').firstMatch(title);
  final trimmed = cut == null ? title : title.substring(0, cut.start);
  return trimmed.isNotEmpty ? trimmed : (best ?? 'Untitled chapter');
}
