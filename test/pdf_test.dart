import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:audiobook/books/pdf_book.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Lays out a small typeset novel: title page, printed contents (printed
/// page 1 = PDF page 3), running header and page numbers, indented
/// paragraphs and words hyphenated across lines and pages.
List<int> novelPdf({bool bookmarks = false, bool contents = true}) {
  final doc = PdfDocument();
  final font = PdfStandardFont(PdfFontFamily.timesRoman, 11);
  final big = PdfStandardFont(PdfFontFamily.timesRoman, 20);
  var y = 0.0;
  late PdfPage page;
  void newPage() {
    page = doc.pages.add();
    y = 40;
  }

  void line(String text, {double x = 40, PdfFont? f, double at = -1}) {
    page.graphics.drawString(text, f ?? font,
        bounds: Rect.fromLTWH(x, at >= 0 ? at : y, 460, 20));
    if (at < 0) y += 16;
  }

  newPage();
  line('The Lighthouse Keeper', f: big, at: 200);
  line('A Novel', at: 240);
  if (contents) {
    newPage();
    line('Contents');
    line('Chapter 1 The Storm ........ 1');
    line('Chapter 2 The Light ........ 3');
    line('Chapter 3 The Return ........ 5');
  }
  final chapters = [
    ('The Storm', [
      ['The wind came off the sea in long grey sheets, and the keeper', 'watched it from the gallery with his hands deep in his pock-', 'ets, saying nothing at all.'],
      ['By nightfall the boats were all in, save one.'],
    ]),
    ('The Light', [
      ['He climbed the hundred and twelve steps as he had every', 'night for thirty years, counting them under his breath.'],
      ['At the top the great lens waited, cold and patient.'],
    ]),
    ('The Return', [
      ['Morning found the last boat drawn up on the shingle, its', 'crew asleep in the lee of the wall, alive and unhurt.'],
      ['The keeper went down to them with bread and hot tea.'],
    ]),
  ];
  var printed = 0;
  for (final (n, (title, paras)) in chapters.indexed) {
    for (var half = 0; half < 2; half++) {
      newPage();
      printed++;
      line('THE LIGHTHOUSE KEEPER', x: 200, at: 15); // running header
      line('$printed', x: 280, at: 760); // page number
      if (half == 0) {
        final mark = page;
        line('Chapter ${n + 1}');
        line(title);
        y += 10;
        if (bookmarks) {
          doc.bookmarks.add('Chapter ${n + 1}: $title').destination =
              PdfDestination(mark, const Offset(0, 0));
        }
      }
      for (final para in half == 0 ? paras : paras.reversed) {
        for (final (i, l) in para.indexed) {
          line(l, x: i == 0 ? 58 : 40); // first line indented
        }
      }
    }
  }
  final bytes = doc.saveSync();
  doc.dispose();
  return bytes;
}

Uint8List _bytes(List<int> b) => Uint8List.fromList(b);

/// One page set in two columns: four short lines on the left (x 40) and
/// four on the right (x 280), row by row like a magazine page. Lines are
/// kept short so they fit their boxes: overflowing text would be clipped
/// from the extraction and the test would prove nothing.
List<int> twoColumnPdf() {
  final doc = PdfDocument();
  final font = PdfStandardFont(PdfFontFamily.timesRoman, 11);
  final page = doc.pages.add();
  const left = [
    'Left line one here told first.',
    'Left line two here told second.',
    'Left line three here told third.',
    'Left line four here told fourth.',
  ];
  const right = [
    'Right line one here told fifth.',
    'Right line two here told sixth.',
    'Right line three here told seventh.',
    'Right line four here told eighth.',
  ];
  for (var i = 0; i < left.length; i++) {
    page.graphics.drawString(left[i], font,
        bounds: Rect.fromLTWH(40, 40 + i * 28.0, 180, 20));
    page.graphics.drawString(right[i], font,
        bounds: Rect.fromLTWH(280, 40 + i * 28.0, 180, 20));
  }
  final bytes = doc.saveSync();
  doc.dispose();
  return bytes;
}

void main() {
  test('printed contents with a page offset gives the chapters', () async {
    final book = await readPdf(_bytes(novelPdf()), fallbackTitle: 'lighthouse.pdf');
    expect(book.chapters.map((c) => c.title), [
      'Front matter',
      'Chapter 1 The Storm',
      'Chapter 2 The Light',
      'Chapter 3 The Return',
    ]);
    expect(book.chapters.first.skippable, isTrue);
    final ch1 = book.chapters[1].paragraphs!;
    expect(ch1.first, 'Chapter 1 The Storm');
    // Hyphenated "pock-/ets" is rejoined; paragraphs split at indents.
    expect(ch1[1],
        'The wind came off the sea in long grey sheets, and the keeper watched '
        'it from the gallery with his hands deep in his pockets, saying nothing at all.');
    expect(ch1[2], 'By nightfall the boats were all in, save one.');
    // Running header and page numbers never reach the text.
    final all = book.chapters.expand((c) => c.paragraphs!).join(' ');
    expect(all, isNot(contains('THE LIGHTHOUSE KEEPER')));
    final ch2 = book.chapters[2].paragraphs!.join(' ').replaceAll('Chapter 2', '');
    expect(RegExp(r'(^| )\d( |$)').hasMatch(ch2), isFalse, reason: ch2);
  });

  test('bookmarks win when present', () async {
    final book = await readPdf(_bytes(novelPdf(bookmarks: true)));
    expect(book.chapters.map((c) => c.title).skip(1),
        ['Chapter 1: The Storm', 'Chapter 2: The Light', 'Chapter 3: The Return']);
  });

  test('no contents and no bookmarks: "Chapter" headings are found', () async {
    final book = await readPdf(_bytes(novelPdf(contents: false)));
    expect(book.chapters.map((c) => c.title).skip(1),
        ['Chapter 1 The Storm', 'Chapter 2 The Light', 'Chapter 3 The Return']);
  });

  test('chapters keep their start page; nothing is invented without an outline',
      () async {
    final withToc =
        await readPdf(_bytes(novelPdf()), fallbackTitle: 'lighthouse.pdf');
    // Real titles from the file, each with the page it starts on.
    final pages = withToc.chapters.map((c) => c.page).toList();
    expect(pages.first, 1); // "Front matter" starts at the first page
    expect(pages.every((n) => n != null && n >= 1), isTrue);
    expect([...pages]..sort(), pages, reason: 'pages go forward');

    // No bookmarks, contents or headings: fixed page ranges labelled by
    // page, never a made-up title (and no repeated page subtitle).
    PdfLine line(int page, double top, String text) =>
        PdfLine(page, top, 30, 330, 12, text);
    final plain = buildPdfBook([
      for (var p = 0; p < 25; p++)
        [line(p, 50, 'Some ordinary story text on page $p goes right here.')],
    ], [], title: 'plain');
    expect(plain.chapters.map((c) => c.title),
        ['Pages 1–10', 'Pages 11–20', 'Pages 21–25']);
    expect(plain.chapters.every((c) => c.page == null), isTrue);
  });

  test('a PDF without text explains that scans are not supported', () {
    final doc = PdfDocument()..pages.add();
    final bytes = doc.saveSync();
    doc.dispose();
    expect(readPdf(_bytes(bytes)),
        throwsA(isA<PdfFormatError>().having((e) => e.message, 'message', contains('scanned'))));
  });

  test('two columns read down one column before the other', () async {
    final book = await readPdf(_bytes(twoColumnPdf()), fallbackTitle: 'two-col.pdf');
    final text = book.chapters.expand((c) => c.paragraphs!).join(' ');
    // All four left-column lines come before any right-column line.
    expect(text.indexOf('told fourth'), lessThan(text.indexOf('told fifth')));
    expect(text, contains('told first'));
    expect(text, contains('told eighth'));
  });

  test('a half-scanned PDF is refused with the bad page numbers', () {
    PdfLine line(int page, double top, String text) =>
        PdfLine(page, top, 30, 330, 12, text);
    final pages = [
      for (var p = 0; p < 20; p++)
        if (p == 5 || p == 6 || p == 12)
          <PdfLine>[] // scanned pages with no text layer
        else
          [line(p, 50, 'This page number $p has plenty of story text here.')],
    ];
    expect(() => buildPdfBook(pages, [], title: 'mixed'),
        throwsA(isA<PdfFormatError>().having((e) => e.message, 'message', contains('6–7, 13'))));
    // A couple of blank pages (title, illustration) are still fine.
    final mostlyFull = [
      for (var p = 0; p < 20; p++)
        if (p == 3) <PdfLine>[] else [line(p, 50, 'Story text on page $p here.')],
    ];
    expect(buildPdfBook(mostlyFull, [], title: 'ok').chapters, isNotEmpty);
  });

  final dir = Platform.environment['BOOK_FIXTURES_DIR'];
  final file = dir == null ? null : File(p.join(dir, 'planet-alice.pdf'));
  test('real book: Alice PDF from Planet eBook', () async {
    final watch = Stopwatch()..start();
    final book = await readPdf(file!.readAsBytesSync());
    // ignore: avoid_print
    print('parsed in ${watch.elapsedMilliseconds} ms: "${book.title}", '
        '${book.chapters.length} chapters');
    for (final c in book.chapters) {
      final words = c.paragraphs!.fold(0, (n, t) => n + t.split(' ').length);
      // ignore: avoid_print
      print('  ${c.skippable ? '(skip) ' : ''}${c.title} — $words words, '
          '${c.paragraphs!.length} paragraphs');
    }
    final story = book.chapters.where((c) => c.title.startsWith('Chapter'));
    expect(story.length, 12);
    final ch1 = story.first.paragraphs!;
    // ignore: avoid_print
    print('  ch1 opens: ${ch1.take(3).join(' | ')}');
    expect(ch1.join(' '), contains('Alice was beginning to get very tired'));
    expect(ch1.join(' '), contains('fortunately was just in time'));
    final all = story.expand((c) => c.paragraphs!).join(' ');
    expect(all, isNot(contains('Planet eBook')));
  }, skip: file == null || !file.existsSync() ? 'no fixture' : false);

  group('long contents lists', () {
    PdfLine line(int page, double top, String text) =>
        PdfLine(page, top, 30, 330, 12, text);

    test('every contents page is read, with wrapped and glued entries', () {
      final pages = [
        [line(0, 50, 'My Novel')],
        [
          line(1, 50, 'Table of Contents'),
          line(1, 70, 'Chapter 1: Arrival ........................ 5'),
          line(1, 90, 'Chapter 2: A Very Long Title That'),
          line(1, 110, 'Wraps ........................ 12'),
          line(1, 130, 'Chapter 3: Night .......... 20 Chapter 4: Day ...... 27'),
        ],
        [
          line(2, 50, 'Chapter 5: The Cut-off Number .......... 3'), // truncated
          line(2, 70, 'Chapter 6: Morning ........................ 41'),
          line(2, 90, 'Chapter 7: Dusk ........................'),  // no number
          line(2, 110, 'Chapter 8: Home ........................ 55'),
        ],
        [line(3, 50, 'Chapter 1: Arrival'), line(3, 70, 'The story begins here.')],
      ];
      expect(findPrintedToc(pages), [
        ('Chapter 1: Arrival', 5),
        ('Chapter 2: A Very Long Title That Wraps', 12),
        ('Chapter 3: Night', 20),
        ('Chapter 4: Day', 27),
        ('Chapter 6: Morning', 41),
        ('Chapter 8: Home', 55),
      ]);
    });

    test('the source that finds more chapters wins', () {
      List<PdfMark> marks(int n) => [for (var i = 0; i < n; i++) PdfMark('C$i', i * 5)];
      // Contents cut short (20) vs headings throughout the book (270).
      expect(chooseChapters(bookmarks: [], contents: marks(20), headings: marks(270)).length, 270);
      // Bookmarks win unless something finds clearly more.
      expect(chooseChapters(bookmarks: marks(12), contents: [], headings: marks(12)).first.title, 'C0');
      expect(chooseChapters(bookmarks: marks(3), contents: [], headings: marks(40)).length, 40);
    });

    test('only real headings start chapters', () {
      List<PdfLine> page(int n, String first) =>
          [line(n, 50, first), line(n, 70, 'More text of the page follows here.')];
      final marks = findHeadings([
        page(0, 'Chapter 12: The Bridge'),
        page(1, 'part of the cumbersome setup for ritualistic magic would be'),
        page(2, 'book had originated from a primitive worship of the moon'),
        page(3, 'CHAPTER IV.'),
        page(4, 'Part Two'),
        page(5, 'Prologue'),
        page(6, 'Chapter seven of the law said nothing about it at all.'),
      ]);
      expect(marks.map((m) => m.page), [0, 3, 4, 5]);
    });

    test('ligatures become plain letters the voice can say', () {
      final fi = String.fromCharCode(0xFB01), fl = String.fromCharCode(0xFB02);
      final ffi = String.fromCharCode(0xFB03);
      expect(cleanText('in${fl}icted on the ${fi}rst day, suf${fi}cient and ${ffi}x'),
          'inflicted on the first day, sufficient and ffix');
    });

    test('a page read without positions has its glued words separated', () {
      PdfLine at(int page, String text) => PdfLine(page, 50, 30, 330, 12, text);
      final book = [
        // The rest of the book (each word used more than once).
        for (var copy = 0; copy < 2; copy++)
          for (final s in [
            'These waters are filled with voices that must have a meaning.',
            'He was tall and the person can the giant king hear us?',
            'The Giant King’s Court must have been filled.',
            'Klein inwardly agreed, muscular Haim nodded.',
          ])
            [at(0, s)],
        [
          PdfLine(4, 0, 0, 1e6, 0,
              'these waters arefilled with voicesthat musthave the GiantKing’s '
              'Court.“Leave it,”Klein said,as the tallperson—muscularHaim—waited.',
              unpositioned: true),
        ],
      ];
      final repaired = repairUnpositioned(book).last.single;
      expect(repaired.text,
          'these waters are filled with voices that must have the Giant King’s '
          'Court. “Leave it,” Klein said, as the tall person—muscular Haim—waited.');
      // Words the book never uses whole or in two parts are left alone.
      expect(unglue('Feysac and Cattleya', {'and': 9}), 'Feysac and Cattleya');
    });

    test('kerning splits and soft hyphens are repaired', () {
      expect(cleanText('R ing out the Old, R ing in the New'), 'Ring out the Old, Ring in the New');
      expect(cleanText('The W orld and Y our Luck'), 'The World and Your Luck');
      expect(cleanText('A man and I went'), 'A man and I went');
      expect(cleanText('The Same${String.fromCharCode(0xAD)}old'), 'The Same-old');
    });
  });

  // One of the user's own novel PDFs, kept outside the project: Vol. 2
  // (1,889 pages, a 13-page contents list) or Vol. 3 (2,340 pages, 4 of
  // which the PDF library can't lay out).
  final novel = Platform.environment['NOVEL_PDF'];
  test('real book: a 2,000-page novel PDF', () async {
    final watch = Stopwatch()..start();
    var progressCalls = 0;
    final workers = int.tryParse(Platform.environment['PDF_WORKERS'] ?? '') ?? 4;
    final book = await readPdf(File(novel!).readAsBytesSync(),
        workers: workers, onProgress: (_, _) => progressCalls++);
    final story = book.chapters.where((c) => c.title.startsWith('Chapter')).toList();
    final numbers = [
      for (final c in story) int.parse(RegExp(r'Chapter (\d+)').firstMatch(c.title)!.group(1)!),
    ];
    final words = story.fold(0, (n, c) => n + c.paragraphs!.fold(0, (m, t) => m + t.split(' ').length));
    // ignore: avoid_print
    print('parsed in ${watch.elapsedMilliseconds} ms with $workers workers: '
        '${book.chapters.length} sections, chapters ${numbers.first}–${numbers.last}, '
        '$words words; last: "${story.last.title}"; '
        'peak memory ${ProcessInfo.maxRss >> 20} MB');
    final missing = [
      for (var n = numbers.first; n <= numbers.last; n++)
        if (!numbers.contains(n)) n,
    ];
    expect(missing, isEmpty, reason: 'every chapter number present');
    // No false breaks inside the story at pages that happen to start with
    // "part of…" or "book had…": other sections (front matter, a
    // bookmarked "Synopsis" or "Characters" appendix) only come before the
    // first chapter or after the last.
    final firstChapter = book.chapters.indexOf(story.first);
    final lastChapter = book.chapters.indexOf(story.last);
    expect(lastChapter - firstChapter + 1, story.length,
        reason: book.chapters
            .sublist(firstChapter, lastChapter + 1)
            .map((c) => c.title)
            .where((t) => !t.startsWith('Chapter'))
            .join(' | '));
    expect(numbers, orderedEquals([...numbers]..sort()));
    expect(numbers.toSet().length, numbers.length, reason: 'no duplicates');
    expect(story.every((c) => c.paragraphs!.first.startsWith('Chapter')), isTrue);
    expect(story.map((c) => c.title).where((t) => RegExp(r'\b[B-HJ-Z] [a-z]').hasMatch(t)), isEmpty);
    expect(progressCalls, greaterThan(1000));
    final all = book.chapters.expand((c) => c.paragraphs!).join(' ');
    expect(RegExp('[${String.fromCharCode(0xFB00)}-${String.fromCharCode(0xFB06)}]').hasMatch(all),
        isFalse, reason: 'no ligature characters left for the voice to trip over');
  }, skip: novel == null || !File(novel).existsSync() ? 'set NOVEL_PDF' : false,
      timeout: const Timeout(Duration(minutes: 10)));
}
