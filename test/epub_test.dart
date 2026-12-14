import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:audiobook/books/epub.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Builds a small EPUB in memory from {path: content}.
List<int> _epub(Map<String, String> files) {
  final a = Archive()
    ..addFile(ArchiveFile.string('mimetype', 'application/epub+zip'))
    ..addFile(ArchiveFile.string('META-INF/container.xml', '''<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles><rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>'''));
  files.forEach((path, content) => a.addFile(ArchiveFile.string(path, content)));
  return ZipEncoder().encodeBytes(a);
}

String _opf({required List<String> spine, bool nav = false, bool ncx = false}) => '''<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>The Test Book</dc:title><dc:creator>A. Writer</dc:creator>
  </metadata>
  <manifest>
    ${nav ? '<item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>' : ''}
    ${ncx ? '<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>' : ''}
    ${[for (final s in spine) '<item id="$s" href="text/$s.xhtml" media-type="application/xhtml+xml"/>'].join()}
  </manifest>
  <spine${ncx ? ' toc="ncx"' : ''}>${[for (final s in spine) '<itemref idref="$s"/>'].join()}</spine>
</package>''';

String _xhtml(String body) =>
    '<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>x</title></head><body>$body</body></html>';

String _para(String label, int n) => [
      for (var i = 0; i < n; i++)
        '<p>$label paragraph $i, with enough words in it to read like a real sentence of the story.</p>'
    ].join();

void main() {
  test('EPUB 3 nav with two chapters inside one document', () {
    final book = readEpub(_epub({
      'OPS/book.opf': _opf(spine: ['cover', 'body'], nav: true),
      'OPS/nav.xhtml': _xhtml('''<nav epub:type="toc"><ol>
          <li><a href="text/cover.xhtml">Cover</a></li>
          <li><a href="text/body.xhtml#c1">Chapter 1: Arrival&nbsp;</a></li>
          <li><a href="text/body.xhtml#c2">Chapter 2: Departure</a></li></ol></nav>'''),
      'OPS/text/cover.xhtml': _xhtml('<p>The Test Book</p>'),
      'OPS/text/body.xhtml': _xhtml(
          '<h2 id="c1">Chapter 1: Arrival</h2>${_para('First', 3)}'
          '<h2 id="c2">Chapter 2: Departure</h2>${_para('Second', 3)}'),
    }));

    expect(book.title, 'The Test Book');
    expect(book.author, 'A. Writer');
    expect(book.chapters.map((c) => c.title),
        ['Cover', 'Chapter 1: Arrival', 'Chapter 2: Departure']);
    expect(book.chapters.map((c) => c.skippable), [true, false, false]);
    final ch1 = book.chapters[1].paragraphs!;
    expect(ch1.first, 'Chapter 1: Arrival');
    expect(ch1.length, 4);
    expect(ch1.last, startsWith('First paragraph 2'));
    final ch2 = book.chapters[2].paragraphs!;
    expect(ch2.first, 'Chapter 2: Departure');
    expect(ch2.where((t) => t.startsWith('First')), isEmpty);
  });

  test('EPUB 2 NCX spanning several documents per chapter', () {
    final book = readEpub(_epub({
      'OPS/book.opf': _opf(spine: ['a', 'b', 'c'], ncx: true),
      'OPS/toc.ncx': '''<?xml version="1.0"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><navMap>
  <navPoint id="1"><navLabel><text>One</text></navLabel><content src="text/a.xhtml"/></navPoint>
  <navPoint id="2"><navLabel><text>Two</text></navLabel><content src="text/c.xhtml"/></navPoint>
</navMap></ncx>''',
      'OPS/text/a.xhtml': _xhtml(_para('A', 2)),
      'OPS/text/b.xhtml': _xhtml(_para('B', 2)),
      'OPS/text/c.xhtml': _xhtml(_para('C', 2)),
    }));
    expect(book.chapters.map((c) => c.title), ['One', 'Two']);
    // Chapter One runs through a.xhtml and b.xhtml, stopping where Two starts.
    expect(book.chapters[0].paragraphs!.map((t) => t[0]).join(), 'AABB');
    expect(book.chapters[1].paragraphs!.map((t) => t[0]).join(), 'CC');
  });

  test('without a table of contents each document is a chapter', () {
    final book = readEpub(_epub({
      'OPS/book.opf': _opf(spine: ['x', 'y']),
      'OPS/text/x.xhtml': _xhtml('<h1>Prologue</h1>${_para('X', 2)}'),
      'OPS/text/y.xhtml': _xhtml(_para('Y', 2)),
    }));
    expect(book.chapters.map((c) => c.title), ['Prologue', 'Section 2']);
  });

  test('the real contents win over the spine, in order, without duplicates', () {
    final book = readEpub(_epub({
      'OPS/book.opf': _opf(spine: ['a', 'b'], nav: true),
      // The same target listed again later (nested lists do this), and a
      // link to a file that is not in the book.
      'OPS/nav.xhtml': _xhtml('''<nav epub:type="toc"><ol>
          <li><a href="text/a.xhtml#x">Alpha</a></li>
          <li><a href="text/a.xhtml#y">Beta</a></li>
          <li><a href="text/missing.xhtml">Ghost</a></li>
          <li><a href="text/a.xhtml#x">Alpha again</a></li>
          <li><a href="text/b.xhtml">Gamma</a></li></ol></nav>'''),
      'OPS/text/a.xhtml': _xhtml(
          '<h2 id="x">Alpha</h2>${_para('A', 2)}<h2 id="y">Beta</h2>${_para('B', 2)}'),
      'OPS/text/b.xhtml': _xhtml(_para('G', 2)),
    }));
    expect(book.chapters.map((c) => c.title), ['Alpha', 'Beta', 'Gamma']);
  });

  test('a one-entry contents is not enough: the spine gives the chapters', () {
    final book = readEpub(_epub({
      'OPS/book.opf': _opf(spine: ['x', 'y'], nav: true),
      'OPS/nav.xhtml': _xhtml(
          '<nav epub:type="toc"><ol><li><a href="text/x.xhtml">Only</a></li></ol></nav>'),
      'OPS/text/x.xhtml': _xhtml('<h1>Prologue</h1>${_para('X', 2)}'),
      'OPS/text/y.xhtml': _xhtml(_para('Y', 2)),
    }));
    expect(book.chapters.map((c) => c.title), ['Prologue', 'Section 2']);
  });

  test('a non-EPUB file gives a clear error', () {
    expect(() => readEpub(utf8.encode('just text')),
        throwsA(isA<EpubFormatError>()));
  });

  final dir = Platform.environment['BOOK_FIXTURES_DIR'];
  for (final name in ['alice-epub3', 'alice-epub2']) {
    final file = dir == null ? null : File(p.join(dir, '$name.epub'));
    test('real book: $name', () {
      final book = readEpub(file!.readAsBytesSync());
      // ignore: avoid_print
      print('$name: "${book.title}" by ${book.author}, ${book.chapters.length} chapters');
      for (final c in book.chapters) {
        final words = c.paragraphs!.fold(0, (n, t) => n + t.split(' ').length);
        // ignore: avoid_print
        print('  ${c.skippable ? '(skip) ' : ''}${c.title} — $words words'
            '${c.paragraphs!.isEmpty ? '' : ' — starts "${c.paragraphs!.first.length > 50 ? c.paragraphs!.first.substring(0, 50) : c.paragraphs!.first}"'}');
      }
      final story = book.chapters.where((c) => c.title.startsWith('CHAPTER'));
      expect(story.length, 12);
      expect(story.first.paragraphs!.first, contains('Down the Rabbit-Hole'));
      expect(story.every((c) => !c.skippable), isTrue);
    }, skip: file == null || !file.existsSync() ? 'no fixture' : false);
  }
}
