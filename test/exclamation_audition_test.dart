// Speaks novel lines full of interjections ("Ahh!", "Pa!", "Boom!") the way
// the reader would — through LoadedChapter — with each catalog voice, and
// writes one WAV per utterance plus index.tsv, to listen to or analyse.
// Run with AUDITION=1; skipped otherwise.
import 'dart:ffi';
import 'dart:io';

import 'package:audiobook/audio/loudness.dart';
import 'package:audiobook/audio/wav.dart';
import 'package:audiobook/reader/utterances.dart';
import 'package:audiobook/text/sentences.dart';
import 'package:audiobook/tts/tts_engine.dart';
import 'package:audiobook/tts/voice_catalog.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:audiobook/web/chapter_extractor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const exclamationLines = [
  '"Ahh!" Klein screamed, clutching his head.',
  'Pa! The whip cracked across his back.',
  'Boom! The door exploded inward.',
  'Bang! Bang! Two shots rang out in the night.',
  '"Ahhhhh!" The scream echoed down the corridor.',
  'Hmm. He frowned at the letter for a long time.',
  '"Huh?" Benson looked up from his newspaper.',
  'Peng! The table split in two.',
  'Hong! Thunder rolled across the sky.',
  '"Ugh..." He rubbed his aching temples.',
  'Whoosh! A gust of wind blew out the candle.',
  '"Pfft, hahaha!" Leonard burst out laughing.',
  'Crack! The ice gave way beneath his feet.',
  '"Nooooo!" she cried.',
  'BOOM! The whole building shook.',
  'Ah, so that is how it works.',
  'She set the package down and waited by the window.',
];

void main() {
  final root = Directory(Platform.environment['VOICE_TEST_DIR'] ??
      'C:/Users/DELL/dev/test-assets');
  final enabled = Platform.environment['AUDITION'] == '1';
  final only = Platform.environment['AUDITION_ONLY'];
  final outDir = Platform.environment['AUDITION_OUT'] ?? p.join('build', 'exclaim');

  setUpAll(() {
    if (!Platform.isWindows || !enabled) return;
    final dir = p.join(Platform.environment['LOCALAPPDATA']!, 'Pub', 'Cache',
        'hosted', 'pub.dev', 'sherpa_onnx_windows-1.13.8', 'windows');
    DynamicLibrary.open(p.join(dir, 'onnxruntime.dll'));
    DynamicLibrary.open(p.join(dir, 'sherpa-onnx-c-api.dll'));
  });

  // AUDITION_TEXTS: a file of one utterance per line, spoken exactly as
  // written (to compare ways of phrasing the same interjection).
  final textsFile = Platform.environment['AUDITION_TEXTS'];

  test('exclamations', () async {
    final texts = textsFile == null
        ? null
        : File(textsFile).readAsLinesSync().where((l) => l.trim().isNotEmpty).toList();
    final chapter = LoadedChapter.build(
        0,
        ExtractedChapter(
          url: Uri.parse('book://test/0'),
          title: '',
          paragraphs: exclamationLines,
          next: null,
          previous: null,
          method: ExtractMethod.heuristic,
          tabTitle: '',
        ));
    final store = VoiceStore.at(root);
    final index = StringBuffer('voice\tfile\tline\ttext\n');
    for (final voice in voiceCatalog) {
      if (only != null && !voice.id.contains(only)) continue;
      if (!Directory(p.join(root.path, voice.pack.id)).existsSync()) continue;
      final engine = await TtsEngine.start(await store.locate(voice), numThreads: 4);
      final dir = Directory(p.join(outDir, voice.id))..createSync(recursive: true);
      // AUDITION_AS_READER=1: each line goes through the reader's speech
      // preparation first (abbreviations spelled out, short pieces joined).
      final asReader = Platform.environment['AUDITION_AS_READER'] == '1';
      final spoken = texts == null
          ? [for (final u in chapter.utterances) u.text]
          : [for (final t in texts) asReader ? joinForSpeech([t]) : t];
      for (final (i, text) in spoken.indexed) {
        final r = await engine.synthesize(text);
        final name = '${i.toString().padLeft(3, '0')}.wav';
        await writeWav(File(p.join(dir.path, name)),
            asReader ? normalizeLoudness(r.samples, r.sampleRate) : r.samples, r.sampleRate);
        index.writeln('${voice.id}\t$name\t$i\t$text');
      }
      engine.dispose();
    }
    File(p.join(outDir, 'index.tsv')).writeAsStringSync(index.toString());
  }, skip: enabled ? false : 'set AUDITION=1', timeout: const Timeout(Duration(minutes: 20)));
}
