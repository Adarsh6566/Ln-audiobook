/// The result of reading a PDF or EPUB: its title and chapter list. Each
/// chapter either already carries its text (EPUB, cheap to extract up front)
/// or a locator to extract it later (PDF, where text extraction is slow).
library;

class ImportedChapter {
  final String title;

  /// Text paragraphs, or null if they're extracted on demand via [locator].
  final List<String>? paragraphs;

  /// Book-format-specific address of the chapter (e.g. a PDF page range).
  final String? locator;

  /// Front/back matter (cover, copyright, contents…): listed, shown dimmed,
  /// and skipped when reading on from the previous chapter.
  final bool skippable;

  /// First page (1-based) when the format has pages and the title is a real
  /// heading, not a generated page range.
  final int? page;

  const ImportedChapter(this.title,
      {this.paragraphs, this.locator, this.skippable = false, this.page});
}

class ImportedBook {
  final String title;
  final String? author;
  final List<ImportedChapter> chapters;

  const ImportedBook(this.title, this.author, this.chapters);
}

final _frontBackMatter = RegExp(
  r'^(cover|title\s*page|half\s*title|copyright|contents|table of contents|'
  r'toc|dedication|epigraph|acknowledg|about the (author|publisher)|'
  r'also by|other books by|praise for|index|bibliography|imprint|colophon|'
  r'license|the full project gutenberg|end of the project gutenberg|'
  r'project gutenberg)',
  caseSensitive: false,
);

/// Whether a chapter is front/back matter rather than story, from its title
/// and how much text it has.
bool looksSkippable(String title, int words) =>
    _frontBackMatter.hasMatch(title.trim()) || words < 40;
