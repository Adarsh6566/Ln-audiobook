/// Asks the configured AI provider which numbered blocks of a page are the chapter text.
/// The model only returns block numbers and links — never story text — so it
/// cannot alter or invent a word of the chapter, and replies stay tiny.
library;

import '../ai/ai_service.dart';
import '../ai/ai_types.dart';
import 'heuristic.dart';
import 'page_blocks.dart';

/// The AI answered but found nothing usable on the page. (Failures talking to
/// the provider are [AiError]s instead.)
class AiFinderError implements Exception {
  final String message;

  /// True when retrying later could help.
  final bool transient;

  const AiFinderError(this.message, {this.transient = false});

  @override
  String toString() => message;
}

class AiFinding {
  final String title;

  /// Inclusive block ranges, sorted and non-overlapping.
  final List<(int, int)> ranges;
  final Uri? next;
  final Uri? previous;

  const AiFinding(this.title, this.ranges, this.next, this.previous);
}

class AiChapterFinder {
  final AiService _ai;

  AiChapterFinder(this._ai);

  Future<AiFinding> find(PageBlocks page, ContentGuess? hint) async {
    // Provider failures are [AiError]s with user-readable text; the
    // extractor turns them into a note and falls back to the heuristic.
    final response = await _ai.generate(
      AiFeature.chapterFinding,
      AiRequest(
        system: _system,
        messages: [AiMessage.user(describePage(page, hint))],
        jsonSchema: _schema,
        schemaName: 'chapter_blocks',
        maxTokens: 1024,
      ),
    );
    return _parse(response.jsonObject(), page);
  }

  AiFinding _parse(Map json, PageBlocks page) {
    final last = page.blocks.length - 1;
    final ranges = <(int, int)>[];
    for (final r in (json['story_ranges'] as List? ?? const []).cast<Map>()) {
      var start = (r['start'] as num).toInt().clamp(0, last);
      var end = (r['end'] as num).toInt().clamp(0, last);
      if (start > end) (start, end) = (end, start);
      ranges.add((start, end));
    }
    ranges.sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(int, int)>[];
    for (final r in ranges) {
      if (merged.isNotEmpty && r.$1 <= merged.last.$2 + 1) {
        final prev = merged.removeLast();
        merged.add((prev.$1, r.$2 > prev.$2 ? r.$2 : prev.$2));
      } else {
        merged.add(r);
      }
    }
    if (merged.isEmpty) {
      throw const AiFinderError('The AI found no story text on this page.');
    }
    Uri? link(Object? v) {
      if (v is! String || v.trim().isEmpty) return null;
      try {
        final u = page.url.resolve(v.trim());
        return u.isScheme('http') || u.isScheme('https') ? u : null;
      } on FormatException {
        return null;
      }
    }

    final title = (json['title'] as String?)?.trim() ?? '';
    return AiFinding(
      title.isEmpty ? guessTitle(page, null) : title,
      merged,
      link(json['next_chapter_url']),
      link(json['previous_chapter_url']),
    );
  }
}

/// The page as the model sees it: numbered block previews plus the links
/// that could be chapter navigation. Previews keep the request small; the
/// start and end of a block are enough to judge what it is.
String describePage(PageBlocks page, ContentGuess? hint) {
  final preview = page.blocks.length > 600 ? 80 : 150;
  final out = StringBuffer()
    ..writeln('URL: ${page.url}')
    ..writeln('Tab title: ${page.documentTitle}');
  if (hint != null) {
    out.writeln('A simple heuristic guessed the story is blocks '
        '${hint.start}-${hint.end}; verify and correct this.');
  }
  out.writeln('\nBLOCKS (index, tag, text preview, total length):');
  for (final b in page.blocks.take(1500)) {
    final text = b.text.length <= preview
        ? b.text
        : '${b.text.substring(0, preview)}…';
    final links = b.linkDensity > 0.5 ? ' [mostly links]' : '';
    out.writeln('[${b.index}] ${b.tag}$links (${b.text.length}): $text');
  }
  out.writeln('\nLINKS that may be chapter navigation:');
  for (final l in _navigationCandidates(page)) {
    out.writeln('- "${l.text}" -> ${l.url}');
  }
  return out.toString();
}

final _navWords = RegExp(
    r'next|prev|previous|chapter|chap|ch[-_ ]?\d|episode|part|[›»→‹«←]|>>|<<',
    caseSensitive: false);

List<PageLink> _navigationCandidates(PageBlocks page) {
  final seen = <String>{};
  final out = <PageLink>[];
  for (final l in page.links) {
    if (!_navWords.hasMatch('${l.text} ${l.url.path}')) continue;
    if (l.url.host != page.url.host) continue;
    if (!seen.add('${l.text}|${l.url}')) continue;
    out.add(l);
    if (out.length == 40) break;
  }
  return out;
}

const _system = '''You find the chapter text on web novel and article pages so it can be read aloud as an audiobook.

You get the page as numbered text blocks (with short previews) and a list of links. Return:
- story_ranges: inclusive block-index ranges that together make up the chapter's story text, in reading order. Include the chapter's own heading if it is part of the text. Exclude everything else: site menus and navigation, "previous/next chapter" and "table of contents" links, author's or translator's notes and announcements placed before or after the chapter, Patreon/Ko-fi/donation and "support me" requests, credits (translator/editor/proofreader), ads, ratings, tags, share buttons, comment sections, and recommendations. If junk appears in the middle of the story (an ad or a support plea), split the ranges around it.
- title: the chapter title, e.g. "Chapter 12: The Bridge".
- next_chapter_url / previous_chapter_url: copied exactly from the LINKS list, or null if absent.

When unsure whether a short block at the very start or end belongs to the story, leave it out.''';

const _schema = {
  'type': 'object',
  'properties': {
    'title': {'type': 'string'},
    'story_ranges': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'start': {'type': 'integer'},
          'end': {'type': 'integer'},
        },
        'required': ['start', 'end'],
        'additionalProperties': false,
      },
    },
    'next_chapter_url': {
      'anyOf': [
        {'type': 'string'},
        {'type': 'null'},
      ],
    },
    'previous_chapter_url': {
      'anyOf': [
        {'type': 'string'},
        {'type': 'null'},
      ],
    },
  },
  'required': [
    'title',
    'story_ranges',
    'next_chapter_url',
    'previous_chapter_url',
  ],
  'additionalProperties': false,
};
