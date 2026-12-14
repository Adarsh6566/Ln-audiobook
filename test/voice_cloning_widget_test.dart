import 'dart:io';
import 'dart:typed_data';

import 'package:audiobook/audio/voice_sample.dart';
import 'package:audiobook/services/clone_service.dart';
import 'package:audiobook/services/settings.dart';
import 'package:audiobook/services/voice_service.dart';
import 'package:audiobook/tts/clone_profiles.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:audiobook/ui/voice_cloning_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/wav_gen.dart';

/// The voice-cloning screen end to end with a fake picker and player: the
/// explainer and consent, validation messages, naming, listing, renaming and
/// deleting. Real files in a temp folder; the audio maths runs unchanged.
void main() {
  late Directory tmp;
  late CloneService clones;
  late VoiceService voices;
  late Settings settings;
  PickedClip? next;
  final played = <String>[];

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('clone_ui');
    settings = await Settings.load(tmp);
    voices = VoiceService(
        VoiceStore.at(Directory(p.join(tmp.path, 'voices'))), settings);
    clones = CloneService(
        CloneProfileStore(Directory(p.join(tmp.path, 'voice_clones'))),
        settings,
        voices);
    played.clear();
    next = null;
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: VoiceCloningScreen(
        clones: clones,
        voices: voices,
        pick: () async => next,
        inspect: (b) async => inspectBytes(b),
        play: (f, title) async => played.add(title),
      ),
    ));
    await tester.pump();
  }

  Future<void> real(WidgetTester tester, Future<void> Function() f) =>
      tester.runAsync(f).then((_) => tester.pump());

  /// File work started by the UI finishes on the real event loop, but its
  /// continuations run in the test's fake zone: alternate until [done].
  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    expect(done(), isTrue, reason: 'timed out waiting for file work');
    await tester.pumpAndSettle();
  }

  Future<void> startImport(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('create-voice')));
    await tester.pumpAndSettle();
  }

  Future<void> agree(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('consent')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('explainer-continue')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Uint8List good() => wavBytes(speechLike(seconds: 16), rate: 24000);

  testWidgets('shows what to expect, the model download and no voices yet',
      (tester) async {
    await pump(tester);
    expect(find.text('Voice cloning'), findsOneWidget);
    expect(find.textContaining('never uploaded'), findsOneWidget);
    expect(find.text('None yet.'), findsOneWidget);
    expect(find.byKey(const ValueKey('download-model')), findsOneWidget);
    expect(find.textContaining('English only'), findsWidgets);
    expect(find.textContaining('Phones have not been measured'), findsOneWidget);
  });

  testWidgets('the explainer needs the consent box before a file is chosen',
      (tester) async {
    var picked = false;
    await tester.pumpWidget(MaterialApp(
      home: VoiceCloningScreen(
        clones: clones,
        voices: voices,
        pick: () async {
          picked = true;
          return null;
        },
        inspect: (b) async => inspectBytes(b),
        play: (f, t) async {},
      ),
    ));
    await startImport(tester);
    expect(find.text('Before you import'), findsOneWidget);
    expect(find.textContaining('10 to 20 seconds'), findsOneWidget);
    expect(find.textContaining('WAV or MP3 file'), findsOneWidget);
    expect(find.textContaining('permission'), findsOneWidget);

    var button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('explainer-continue')));
    expect(button.onPressed, isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(picked, isFalse);

    await startImport(tester);
    await tester.tap(find.byKey(const ValueKey('consent')));
    await tester.pump();
    button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('explainer-continue')));
    expect(button.onPressed, isNotNull);
  });

  testWidgets('a recording that cannot be used says why and creates nothing',
      (tester) async {
    await pump(tester);
    next = PickedClip('quiet.wav', wavBytes(Float32List(24000 * 8)));
    await startImport(tester);
    await agree(tester);
    await tester.pumpAndSettle();
    expect(find.text("This recording can't be used"), findsOneWidget);
    expect(find.textContaining('silent'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(clones.profiles, isEmpty);

    next = PickedClip('song.m4a',
        Uint8List.fromList('\x00\x00\x00\x20ftypM4A ......'.codeUnits));
    await startImport(tester);
    await agree(tester);
    await tester.pumpAndSettle();
    expect(find.textContaining('M4A'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(clones.profiles, isEmpty);
  });

  testWidgets('an MP3 can be imported, named and becomes a voice',
      (tester) async {
    await pump(tester);
    next = PickedClip('Narration 1.mp3',
        File('test/fixtures/voice_mp3/stereo_44k_128k.mp3').readAsBytesSync());
    await startImport(tester);
    await agree(tester);
    await tester.pumpAndSettle();
    expect(find.text('Name this voice'), findsOneWidget);
    await tester.tap(find.text('Create voice'));
    await tester.pump();
    await until(tester, () => clones.profiles.isNotEmpty);
    expect(clones.profiles.single.usable, isTrue);
  });

  testWidgets('an MP3 at a low sample rate is refused with advice',
      (tester) async {
    await pump(tester);
    next = PickedClip('memo.mp3',
        File('test/fixtures/voice_mp3/mono_22k_32k.mp3').readAsBytesSync());
    await startImport(tester);
    await agree(tester);
    await tester.pumpAndSettle();
    expect(find.text("This recording can't be used"), findsOneWidget);
    expect(find.textContaining('22.05 kHz'), findsOneWidget);
    expect(clones.profiles, isEmpty);
  });

  testWidgets('the explainer offers WAV and MP3', (tester) async {
    await pump(tester);
    await startImport(tester);
    expect(find.textContaining('A WAV or MP3 file'), findsOneWidget);
  });

  testWidgets('import, name, list, hear, rename and delete a voice',
      (tester) async {
    await pump(tester);
    next = PickedClip('my_reading-sample.wav', good());
    await startImport(tester);
    await agree(tester);
    await tester.pumpAndSettle();

    // Naming step, suggested from the file name.
    expect(find.text('Name this voice'), findsOneWidget);
    expect(find.textContaining('seconds of speech after trimming'),
        findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('voice-name')), 'Mum');
    await tester.tap(find.text('Create voice'));
    await tester.pump();
    await until(tester, () => clones.profiles.isNotEmpty);

    expect(clones.profiles.single.name, 'Mum');
    expect(find.text('Mum'), findsOneWidget);
    // The voice is now selectable in the normal voice list.
    expect(settings.allVoices.map((v) => v.name), contains('Mum'));
    expect(settings.cloneVoices.single.id, clones.profiles.single.voiceId);

    // A second recording with the same name is refused in the dialog.
    next = PickedClip('b.wav', wavBytes(speechLike(seconds: 16, seed: 3, level: 0.4)));
    await startImport(tester);
    await agree(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('voice-name')), 'mum');
    await tester.tap(find.text('Create voice'));
    await tester.pump();
    expect(find.textContaining('already have a voice'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(clones.profiles, hasLength(1));

    // Hear the recording.
    await tester.tap(find.byTooltip('Voice actions'));
    await tester.pumpAndSettle();
    expect(find.text('Try this voice'), findsNothing,
        reason: 'needs the model first');
    await tester.tap(find.text('Hear my recording'));
    await tester.pumpAndSettle();
    expect(played, ['Mum (recording)']);

    // Rename.
    await tester.tap(find.byTooltip('Voice actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('voice-name')), 'Mother');
    await tester.tap(find.text('Rename').last);
    await tester.pump();
    await until(tester, () => clones.profiles.single.name == 'Mother');
    expect(find.text('Mother'), findsOneWidget);

    // Delete.
    await tester.tap(find.byTooltip('Voice actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pump();
    await until(tester, () => clones.profiles.isEmpty);
    expect(settings.cloneVoices, isEmpty);
    expect(find.text('None yet.'), findsOneWidget);
  });

  testWidgets('a damaged profile is shown and can be deleted', (tester) async {
    await real(tester, () async {
      final prep = prepare(DecodedAudio(speechLike(seconds: 12), 24000, 1));
      final p0 = await clones.create('Old', prep);
      await clones.store.sampleFile(p0.id).delete();
      await clones.reload();
    });
    await pump(tester);
    expect(find.textContaining('Damaged'), findsOneWidget);
    expect(settings.cloneVoices, isEmpty,
        reason: 'a damaged voice must not be offered');
    await tester.tap(find.byTooltip('Voice actions'));
    await tester.pumpAndSettle();
    expect(find.text('Hear my recording'), findsNothing);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pump();
    await until(tester, () => clones.profiles.isEmpty);
  });
}
