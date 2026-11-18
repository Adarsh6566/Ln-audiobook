/// Turns a picked PDF/EPUB file into a book on the shelf. Parsing runs off
/// the UI isolate (a long PDF takes a while to read) and reports progress.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import '../library/library.dart';
import 'epub.dart';
import 'imported_book.dart';
import 'pdf_book.dart';

class UnsupportedFileError implements Exception {
  @override
  String toString() => 'Only PDF and EPUB files can be imported.';
}

BookKind? kindOf(String fileName) {
  final name = fileName.toLowerCase();
  if (name.endsWith('.epub')) return BookKind.epub;
  if (name.endsWith('.pdf')) return BookKind.pdf;
  return null;
}

/// Imports [bytes]; [onStatus] receives lines like "Reading page 640 of 1889…".
Future<Book> importBook(Library library, String fileName, Uint8List bytes,
    {void Function(String status)? onStatus}) async {
  final kind = kindOf(fileName);
  if (kind == null) throw UnsupportedFileError();
  final title = fileName.replaceAll(RegExp(r'\.(pdf|epub)$', caseSensitive: false), '');
  final status = ReceivePort();
  status.listen((m) => onStatus?.call(m as String));
  try {
    final imported = await Isolate.run(_parseJob(kind, bytes, title, status.sendPort));
    onStatus?.call('Saving ${imported.chapters.length} chapters…');
    return await library.addImported(imported, kind);
  } finally {
    status.close();
  }
}

/// Built by a top-level function so the isolate closure captures only these
/// values (a closure written in [importBook] would drag its context along —
/// the voice-install crash from version 0.1).
Future<ImportedBook> Function() _parseJob(
        BookKind kind, Uint8List bytes, String title, SendPort status) =>
    () async {
      switch (kind) {
        case BookKind.epub:
          return readEpub(bytes);
        case BookKind.pdf:
          var last = 0;
          return readPdf(
            bytes,
            fallbackTitle: title,
            // Leave a core or two for the UI and any playing audio.
            workers: math.max(1, math.min(4, Platform.numberOfProcessors - 2)),
            onProgress: (done, total) {
              if (done - last >= 25 || done == total) {
                last = done;
                status.send('Reading page $done of $total…');
              }
            },
          );
        case BookKind.web:
        case BookKind.photos:
          throw UnsupportedFileError();
      }
    };
