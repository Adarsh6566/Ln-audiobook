/// One entry point for "this HTML → this chapter's text". Tries the cheapest
/// method that works: a saved site recipe, then the AI, then the heuristic.
library;

import '../ai/ai_types.dart';
import 'chapter_splitter.dart';
import 'heuristic.dart';
import 'page_blocks.dart';
import 'ai_finder.dart';
import 'site_recipes.dart';

enum ExtractMethod { siteRecipe, ai, heuristic }

class ExtractedChapter {
  final Uri url;
  final String title;
  final List<String> paragraphs;
  final Uri? next;
  final Uri? previous;
  final ExtractMethod method;

  /// Why a better method wasn't used (e.g. the AI key was rejected).
  final String? note;

  /// The page's tab title, used to name a new book.
  final String tabTitle;

  const ExtractedChapter({
    required this.url,
    required this.title,
    required this.paragraphs,
    required this.next,
    required this.previous,
    required this.method,
    required this.tabTitle,
    this.note,
  });

  ExtractedChapter copyWith({
    Uri? url,
    String? title,
    List<String>? paragraphs,
    Uri? next,
    Uri? previous,
    bool keepNext = true,
    bool keepPrevious = true,
  }) =>
      ExtractedChapter(
        url: url ?? this.url,
        title: title ?? this.title,
        paragraphs: paragraphs ?? this.paragraphs,
        next: keepNext ? (next ?? this.next) : next,
        previous: keepPrevious ? (previous ?? this.previous) : previous,
        method: method,
        tabTitle: tabTitle,
        note: note,
      );

  int get wordCount =>
      paragraphs.fold(0, (n, p) => n + p.split(RegExp(r'\s+')).length);

  Map<String, Object?> toJson() => {
        'url': '$url',
        'title': title,
        'paragraphs': paragraphs,
        'next': next?.toString(),
        'previous': previous?.toString(),
        'method': method.name,
        'tabTitle': tabTitle,
      };

  factory ExtractedChapter.fromJson(Map json) {
    Uri? uri(Object? v) => v == null ? null : Uri.parse(v as String);
    return ExtractedChapter(
      url: Uri.parse(json['url'] as String),
      title: json['title'] as String,
      paragraphs: (json['paragraphs'] as List).cast<String>(),
      next: uri(json['next']),
      previous: uri(json['previous']),
      method: ExtractMethod.values.byName(json['method'] as String),
      tabTitle: json['tabTitle'] as String? ?? '',
    );
  }
}

class NoStoryFoundError implements Exception {
  @override
  String toString() => "Couldn't find any story text on this page.";
}

/// A page that downloaded and extracted but isn't a readable chapter: an
/// ad or index page, a login wall, a paywall notice. The message names
/// the reason and is shown directly in the UI.
class SuspiciousChapterError implements Exception {
  final String message;

  const SuspiciousChapterError(this.message);

  @override
  String toString() => message;
}

class ChapterExtractor {
  final RecipeStore recipes;

  /// Null when no AI provider is set up; extraction then stays offline and free.
  final AiChapterFinder? ai;

  ChapterExtractor(this.recipes, this.ai);

  Future<ExtractedChapter> extract(String html, Uri url,
      {bool forceAi = false}) async {
    final page = PageBlocks.parse(html, url);
    final guess = guessContent(page);

    if (!forceAi) {
      final recipe = recipes.forHost(url.host);
      final blocks = recipe?.apply(page);
      if (blocks != null) {
        return _result(page, guess, blocks.map((b) => b.text).toList(),
            ExtractMethod.siteRecipe);
      }
    }

    String? note;
    if (ai != null) {
      try {
        final found = await ai!.find(page, guess);
        final recipe = SiteRecipe.learn(page, found.ranges);
        if (recipe != null) await recipes.save(recipe);
        return ExtractedChapter(
          url: url,
          title: found.title,
          paragraphs: [
            for (final (start, end) in found.ranges)
              for (var i = start; i <= end; i++) page.blocks[i].text,
          ],
          next: found.next ?? findNextLink(page),
          previous: found.previous ?? findPrevLink(page),
          method: ExtractMethod.ai,
          tabTitle: page.documentTitle,
        );
      } on AiFinderError catch (e) {
        note = '$e Used basic detection instead.';
      } on AiError catch (e) {
        note = '$e Used basic detection instead.';
      }
    }

    if (guess == null) throw NoStoryFoundError();
    final paragraphs = [
      for (var i = guess.start; i <= guess.end; i++) page.blocks[i].text,
    ];
    return _result(page, guess, paragraphs, ExtractMethod.heuristic,
        note: note);
  }

  /// Like [extract], but a page holding several chapters comes back as one
  /// [ExtractedChapter] per chapter, cut at the page's table of contents or
  /// at "Chapter N"-style headings. Page numbers, the site's name and other
  /// noise are dropped from the text. Parts are addressed as
  /// `<page url>#part-1`, `#part-2`…, and only the last carries the page's
  /// "next" link. A page with a single chapter comes back as a list of one.
  /// With [split] false the page is only cleaned, never cut.
  Future<List<ExtractedChapter>> extractChapters(String html, Uri url,
      {bool forceAi = false, bool split = true}) async {
    final whole = await extract(html, url, forceAi: forceAi);
    final page = PageBlocks.parse(html, url);
    final cleaned = cleanNoise(whole.paragraphs, siteNames: _siteNames(page));
    final text = cleaned.isEmpty ? whole.paragraphs : cleaned;
    if (!split) return [whole.copyWith(paragraphs: text)];
    final parts = splitIntoChapters(text,
        toc: page.anchorLabels,
        introTitle: whole.title.isEmpty ? 'Introduction' : whole.title);
    if (parts.length < 2) return [whole.copyWith(paragraphs: text)];

    Uri partUrl(int i) => whole.url.replace(fragment: 'part-${i + 1}');
    return [
      for (final (i, part) in parts.indexed)
        ExtractedChapter(
          url: partUrl(i),
          title: part.title,
          paragraphs: part.paragraphs,
          next: i == parts.length - 1 ? whole.next : partUrl(i + 1),
          previous: i == 0 ? whole.previous : partUrl(i - 1),
          method: whole.method,
          tabTitle: whole.tabTitle,
          note: whole.note,
        ),
    ];
  }

  /// The site's name as the page gives it: the pieces of the tab title and
  /// the host ("example.com" → "example").
  Set<String> _siteNames(PageBlocks page) {
    final host = page.url.host.replaceFirst('www.', '');
    // "Chapter 1 - Novel | Site": the site's name is the last piece.
    final pieces = page.documentTitle.split(RegExp(r'\s+[-|–—•·]\s+'));
    return {
      if (pieces.length > 1) pieces.last,
      host,
      host.split('.').first,
    };
  }

  ExtractedChapter _result(PageBlocks page, ContentGuess? guess,
      List<String> paragraphs, ExtractMethod method,
      {String? note}) {
    if (paragraphs.isEmpty) throw NoStoryFoundError();
    return ExtractedChapter(
      url: page.url,
      title: guessTitle(page, guess),
      paragraphs: paragraphs,
      next: findNextLink(page),
      previous: findPrevLink(page),
      method: method,
      tabTitle: page.documentTitle,
      note: note,
    );
  }
}
