// Runs the real app on this computer and checks the parts that differ on
// Windows: the voice engine, importing a PDF, and playback through
// media_kit. Run with:
//   flutter test integration_test/windows_smoke_test.dart -d windows
// NOVEL_PDF (a real PDF) is optional; without it a generated one is used.
// Playback is muted; the test book is removed afterwards, the voice kept.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:audiobook/books/importer.dart';
import 'package:audiobook/library/library.dart';
import 'package:audiobook/main.dart' as app;
import 'package:audiobook/reader/reader_controller.dart';
import 'package:audiobook/services/app_services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

Future<void> until(bool Function() ok, String what, {Duration limit = const Duration(minutes: 3)}) async {
  final watch = Stopwatch()..start();
  while (!ok()) {
    if (watch.elapsed > limit) fail('Timed out waiting for $what');
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

/// A small three-chapter book, for when no real PDF is given.
Uint8List samplePdf() {
  final doc = PdfDocument();
  final font = PdfStandardFont(PdfFontFamily.timesRoman, 12);
  for (var c = 1; c <= 3; c++) {
    final page = doc.pages.add();
    page.graphics.drawString('Chapter $c', font, bounds: const Rect.fromLTWH(40, 40, 400, 20));
    page.graphics.drawString(
        [
          for (var i = 0; i < 12; i++)
            'The lamps along the harbour burned low while the keeper counted '
                'the ships. Mr. Fool paid 2,000 pounds for the old lighthouse in 1349.',
        ].join(' '),
        font,
        bounds: const Rect.fromLTWH(40, 70, 440, 600));
  }
  final bytes = Uint8List.fromList(doc.saveSync());
  doc.dispose();
  return bytes;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows: voice, PDF import and playback', (tester) async {
    await app.main();
    await tester.pump(const Duration(seconds: 1));
    final s = AppServices.instance;
    await s.player.setVolume(0);
    final logStart = s.playbackLog.lines.length;

    // The voice engine (sherpa-onnx) on Windows, downloading the voice first.
    final download = Stopwatch()..start();
    if (!s.voice.installed) await s.voice.install();
    expect(s.voice.installed, isTrue, reason: s.voice.error);
    debugPrintLine('voice ${s.voice.voice.name} ready (download ${download.elapsed.inSeconds} s)');

    // Importing a PDF.
    final novel = Platform.environment['NOVEL_PDF'];
    final real = novel != null && File(novel).existsSync();
    final bytes = real ? File(novel).readAsBytesSync() : samplePdf();
    final watch = Stopwatch()..start();
    final Book book = await importBook(s.library, real ? 'Test import.pdf' : 'Sample.pdf', bytes);
    debugPrintLine('imported ${book.chapters.length} sections in ${watch.elapsed.inSeconds} s');
    expect(book.chapters.length, greaterThan(1));

    try {
      // Playback through media_kit: audio actually advances.
      final first = book.chapters.indexWhere((c) => !c.skippable);
      await s.reader.listenTo(book, first < 0 ? 0 : first);
      await until(() => s.reader.status == ReaderStatus.reading, 'reading');
      await until(() => s.player.position > const Duration(seconds: 2) || s.reader.sentence > 0,
          'playback to advance');
      expect(s.player.processingState, isNot(ProcessingState.idle));
      await until(() => s.reader.sentence >= 2, 'two sentences played');
      final log = s.playbackLog.lines.skip(logStart).toList();
      debugPrintLine('played to sentence ${s.reader.sentence + 1} of '
          '"${s.reader.chapter?.title}"; log: ${log.join(' | ')}');
      expect(log.where((l) => l.contains('error') || l.contains('Error')), isEmpty);
    } finally {
      await s.reader.close();
      await s.library.remove(book);
      // The test's entries don't belong in the user's playback log.
      await s.playbackLog.clear();
    }
  }, timeout: const Timeout(Duration(minutes: 15)));
}

// ignore: avoid_print
void debugPrintLine(String line) => print('[smoke] $line');
