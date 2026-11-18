/// Shapes text read from page photos into chapters for the shelf.
library;

import '../web/chapter_splitter.dart';
import 'imported_book.dart';

/// Cuts [paragraphs] at chapter headings ("Chapter 3", "అధ్యాయం 3"); text
/// with no headings becomes a single chapter called [fallbackTitle].
List<ImportedChapter> chaptersFromPhotos(
    List<String> paragraphs, String fallbackTitle) {
  final split = splitIntoChapters(paragraphs, introTitle: fallbackTitle);
  if (split.isEmpty) {
    // One chapter: named after its heading when the photos start with one.
    if (paragraphs.length > 1 && isChapterHeading(paragraphs.first)) {
      return [
        ImportedChapter(paragraphs.first.trim(),
            paragraphs: paragraphs.sublist(1)),
      ];
    }
    return [ImportedChapter(fallbackTitle, paragraphs: paragraphs)];
  }
  return [
    for (final c in split) ImportedChapter(c.title, paragraphs: c.paragraphs),
  ];
}
