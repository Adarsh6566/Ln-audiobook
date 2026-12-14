import 'package:audiobook/tts/voice_catalog.dart';
import 'package:audiobook/ui/voice_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The grouped voice list (a separate file: widget tests install a fake
/// HTTP layer that would break the real-socket download tests).
void main() {
  group('voice list widget', () {
    final alan = voiceById('alan');
    final finn = voiceById('kitten-nano-finn');
    final michael = voiceById('michael');

    Future<void> pump(
      WidgetTester tester, {
      Set<String> installed = const {'alan'},
      Map<String, double> progress = const {},
      String? failed,
      String active = 'alan',
      bool phone = false,
      void Function(String)? log,
    }) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VoiceListView(
              voices: [alan, finn, michael],
              activeId: active,
              isInstalled: (v) => installed.contains(v.id),
              progress: progress,
              failedPackId: failed,
              bytesOn: (v) async => 61 * 1024 * 1024,
              showPhoneNote: phone,
              onSelect: (v) => log?.call('select ${v.id}'),
              onDownload: (v) => log?.call('download ${v.id}'),
              onCancel: (v) => log?.call('cancel ${v.id}'),
              onRemove: (v) => log?.call('remove ${v.id}'),
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(); // the on-disk size future resolves
    }

    testWidgets('groups voices under their engine with an active banner',
        (tester) async {
      await pump(tester);
      expect(find.text('Piper'), findsOneWidget);
      expect(find.text('Kitten'), findsOneWidget);
      expect(find.text('Kokoro'), findsOneWidget);
      expect(find.text('Pocket'), findsNothing);
      expect(find.text('Active voice: Alan'), findsOneWidget);
      expect(find.text('Piper engine · English'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget); // the tile chip
      // Engine headings appear in catalogue order.
      double y(String t) => tester.getTopLeft(find.text(t)).dy;
      expect(y('Piper'), lessThan(y('Kitten')));
      expect(y('Kitten'), lessThan(y('Kokoro')));
    });

    testWidgets('shows language, size, installed and not-installed state',
        (tester) async {
      await pump(tester);
      expect(find.textContaining('English · Downloaded · 61.0 MB on disk'),
          findsOneWidget);
      expect(find.textContaining('English · 28 MB download · not downloaded'),
          findsOneWidget);
      expect(find.textContaining('English · 150 MB download'), findsOneWidget);
    });

    testWidgets('download progress shows a percentage and a cancel button',
        (tester) async {
      final log = <String>[];
      await pump(tester,
          progress: {finn.pack.id: 0.4}, log: log.add);
      expect(find.textContaining('Downloading 40% of 28 MB'), findsOneWidget);
      await tester.tap(find.byTooltip(
          'Cancel download (keeps the partial file for resume)'));
      expect(log, ['cancel ${finn.id}']);
    });

    testWidgets('a failed download shows Retry, which downloads again',
        (tester) async {
      final log = <String>[];
      await pump(tester, failed: finn.pack.id, log: log.add);
      expect(find.textContaining('Download failed'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      expect(log, ['download ${finn.id}']);
    });

    testWidgets('delete is offered for installed voices only', (tester) async {
      final log = <String>[];
      await pump(tester, log: log.add);
      expect(find.byType(PopupMenuButton<String>), findsOneWidget);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete download'));
      expect(log, ['remove alan']);
    });

    testWidgets('tapping an installed voice selects it; others download',
        (tester) async {
      final log = <String>[];
      await pump(tester, installed: {'alan', 'kitten-nano-finn'}, log: log.add);
      await tester.tap(find.text('Finn'));
      await tester.tap(find.text('Michael'));
      expect(log, ['select kitten-nano-finn', 'download michael']);
    });

    testWidgets('the active-voice banner follows the selection', (tester) async {
      await pump(tester,
          installed: {'alan', 'kitten-nano-finn'}, active: 'kitten-nano-finn');
      expect(find.text('Active voice: Finn'), findsOneWidget);
      expect(find.text('Kitten engine · English'), findsOneWidget);
    });

    testWidgets('phones are told that Kitten is untested there', (tester) async {
      await pump(tester, phone: true);
      expect(find.textContaining('not yet checked on phones'), findsOneWidget);
      await pump(tester, phone: false);
      expect(find.textContaining('not yet checked on phones'), findsNothing);
    });
  });
}
