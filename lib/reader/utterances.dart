/// A chapter as the narrator reads it: a flat list of sentences, each with
/// the pause that follows it and the paragraph it belongs to (for display).
library;

import '../text/sentences.dart';
import '../web/chapter_extractor.dart';

const sentencePause = Duration(milliseconds: 150);
const paragraphPause = Duration(milliseconds: 450);
const sceneBreakPause = Duration(milliseconds: 1200);
const titlePause = Duration(milliseconds: 900);

class Utterance {
  final String text;
  final Duration pauseAfter;

  /// Index into [LoadedChapter.paragraphs] (where the utterance starts).
  final int paragraph;

  const Utterance(this.text, this.pauseAfter, this.paragraph);
}

class LoadedChapter {
  final int index;
  final ExtractedChapter source;
  final List<Paragraph> paragraphs;
  final List<Utterance> utterances;

  /// For each paragraph, the utterance each of its sentences is spoken in
  /// (a short sentence shares one with its neighbour).
  final List<List<int>> _utteranceOf;

  LoadedChapter._(
    this.index,
    this.source,
    this.paragraphs,
    this.utterances,
    this._utteranceOf,
  );

  /// The utterance that speaks sentence [sentence] of paragraph [paragraph].
  int utteranceAt(int paragraph, int sentence) =>
      _utteranceOf[paragraph][sentence];

  String get title => source.title;

  factory LoadedChapter.build(int index, ExtractedChapter source) {
    var paragraphs = splitIntoParagraphs(source.paragraphs.join('\n'));
    // Announce the chapter unless the text already opens with its heading.
    final opening = paragraphs.isEmpty || paragraphs.first.isSceneBreak
        ? ''
        : paragraphs.first.sentences.join(' ').toLowerCase();
    if (source.title.isNotEmpty &&
        !opening.contains(source.title.toLowerCase().trim())) {
      paragraphs = [
        Paragraph([source.title]),
        ...paragraphs,
      ];
    }

    final utteranceOf = [
      for (final p in paragraphs) List.filled(p.sentences.length, 0),
    ];
    final utterances = <Utterance>[];
    // With a title, the first paragraph is the heading (added above, or the
    // text's own) and is spoken on its own.
    final titled = source.title.trim().isNotEmpty;
    for (final (ui, unit) in speechUnits(
      paragraphs,
      titleFirst: titled,
    ).indexed) {
      for (final (pi, si) in unit.sentences) {
        utteranceOf[pi][si] = ui;
      }
      final (pi, si) = unit.sentences.last;
      final lastInPara = si == paragraphs[pi].sentences.length - 1;
      // A scene break (* * *) is never spoken: it lengthens the pause
      // before it.
      final pause =
          lastInPara &&
              pi + 1 < paragraphs.length &&
              paragraphs[pi + 1].isSceneBreak
          ? sceneBreakPause
          : pi == 0 && paragraphs.length > 1 && lastInPara
          ? titlePause
          : lastInPara
          ? paragraphPause
          : sentencePause;
      utterances.add(Utterance(unit.text, pause, unit.sentences.first.$1));
    }
    return LoadedChapter._(index, source, paragraphs, utterances, utteranceOf);
  }

  /// First utterance of each paragraph, for jumping by tap (-1 for scene
  /// breaks).
  late final List<int> paragraphStarts = [
    for (final u in _utteranceOf) u.isEmpty ? -1 : u.first,
  ];
}
