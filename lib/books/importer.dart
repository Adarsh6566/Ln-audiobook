/// Turns a picked PDF/EPUB file into a book on the shelf. Parsing runs off
/// the UI isolate (a long PDF takes a while to read) and reports progress.
library;

import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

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
    final book = await library.addImported(imported, kind);
    if (kind == BookKind.pdf) {
      // Best-effort first-page art; the generated cover stays the fallback.
      await _savePdfFirstPageCover(library, book, bytes, onStatus);
    }
    return book;
  } finally {
    status.close();
  }
}

/// Renders the PDF's first page at ~400px wide and saves it as the book's
/// cover. Everything pdfrx touches can fail (PDFium native library missing on
/// Windows without Developer Mode, corrupt page one, giant page): any failure
/// silently keeps the generated cover so the import still lands.
Future<void> _savePdfFirstPageCover(
  Library library,
  Book book,
  Uint8List bytes,
  void Function(String status)? onStatus,
) async {
  try {
    onStatus?.call('Painting the cover…');
    final png = await _renderPdfFirstPagePng(bytes);
    if (png != null) await library.saveCoverBytes(book, png);
  } catch (_) {
    // Fall through to the generated cover.
  }
}

/// Opens [bytes] with pdfrx/PDFium on this isolate (deliberately not inside
/// the parse job's isolate, whose closure must stay small) and returns page 1
/// as PNG bytes, or null when anything goes wrong.
Future<Uint8List?> _renderPdfFirstPagePng(Uint8List bytes) async {
  PdfDocument? doc;
  try {
    doc = await PdfDocument.openData(bytes);
    if (doc.pages.isEmpty) return null;
    final page = doc.pages.first;
    if (page.width <= 0 || page.height <= 0) return null;
    var scale = 400 / page.width;
    // A pathological page (a 1pt-wide banner) must not explode into a
    // gigapixel: cap the height and shrink the width along with it.
    if (page.height * scale > 1600) scale = 1600 / page.height;
    final image = await page.renderForDisplay(
      fullWidth: page.width * scale,
      fullHeight: page.height * scale,
    );
    if (image == null) return null;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return null;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  } catch (_) {
    return null;
  } finally {
    try {
      await doc?.dispose();
    } catch (_) {
      // The document never opened; nothing to release.
    }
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
