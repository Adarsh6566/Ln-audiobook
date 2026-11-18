import 'dart:convert';
import 'dart:io';

import 'package:audiobook/text/sentences.dart';
import 'package:audiobook/text/telugu.dart';
import 'package:audiobook/tts/voice_catalog.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('Telugu text', () {
    test('spots Telugu script', () {
      expect(hasTelugu('నమస్కారం'), isTrue);
      expect(hasTelugu('Hello 123'), isFalse);
    });

    test('share of Telugu text tells a Telugu chapter from an English one', () {
      expect(teluguShare(['రాముడు అడవికి వెళ్ళాడు.', 'సీత ఇంట్లో ఉంది.']), 1);
      expect(teluguShare(['He left.', 'She stayed.']), 0);
      expect(teluguShare(['He left.', 'సీత ఇంట్లో ఉంది.']), 0.5);
      expect(teluguShare([]), 0);
    });

    test('number words', () {
      expect(teluguNumberWords(0), 'సున్నా');
      expect(teluguNumberWords(25), 'ఇరవై ఐదు');
      expect(teluguNumberWords(100), 'వంద');
      expect(teluguNumberWords(105), 'నూట ఐదు');
      expect(teluguNumberWords(200), 'రెండు వందలు');
      expect(teluguNumberWords(250), 'రెండు వందల యాభై');
      expect(teluguNumberWords(1000), 'వెయ్యి');
      expect(teluguNumberWords(2024), 'రెండు వేల ఇరవై నాలుగు');
      expect(teluguNumberWords(100000), 'లక్ష');
      expect(teluguNumberWords(10000000), 'కోటి');
    });

    test('numbers inside text, including Telugu digits', () {
      expect(spellOutTeluguNumbers('వయసు 25 ఏళ్ళు'), 'వయసు ఇరవై ఐదు ఏళ్ళు');
      expect(spellOutTeluguNumbers('౫౦%'), 'యాభై శాతం');
      expect(spellOutTeluguNumbers('₹500'), 'ఐదు వందలు రూపాయలు');
      expect(spellOutTeluguNumbers('3.5'), 'మూడు పాయింట్ ఐదు');
    });

    test('cleaning drops invisible characters, symbols and quote marks', () {
      expect(
          normalizeForSpeech('రాము‌డు ★ “అడవికి” *వెళ్ళాడు*!!! 😀'),
          'రాముడు అడవికి వెళ్ళాడు !');
      // English is left alone.
      expect(normalizeForSpeech('“Hello,” he said — *really*.'),
          '“Hello,” he said — *really*.');
    });

    test('splits sentences at . ? ! and danda', () {
      final s = splitSentences(
          'రాముడు అడవికి వెళ్ళాడు. సీత ఎక్కడ ఉంది? ఆమె ఇంట్లో ఉంది। అందరూ సంతోషించారు.');
      expect(s.length, 4);
    });

    test('short-sentence check counts Telugu words', () {
      expect(isShortSentence('అయ్యో!'), isTrue);
      expect(isShortSentence('రాముడు అడవికి వెళ్ళాడు.'), isFalse);
    });

    test('a Telugu paragraph is not merged into one blob', () {
      final paras = splitIntoParagraphs(
          'రాముడు అడవికి వెళ్ళాడు. అక్కడ ఒక పెద్ద చెట్టు కనిపించింది.');
      final units = speechUnits(paras);
      expect(units.length, 2);
      expect(units.first.text, contains('రాముడు'));
    });
  });

  group('Telugu voices', () {
    final telugu = voiceCatalog.where((v) => v.lang == 'te').toList();

    test('three are offered, each from the Piper Telugu repo folder', () {
      expect(telugu.map((v) => v.id),
          ['telugu-padmavathi', 'telugu-maya', 'telugu-venkatesh']);
      final maya = telugu[1].pack;
      expect(maya.rawPiper, isTrue);
      expect(maya.espeakVoice, 'te');
      expect(maya.downloads.first.$2.toString(),
          'https://huggingface.co/rhasspy/piper-voices/resolve/main/'
          'te/te_IN/maya/medium/te_IN-maya-medium.onnx');
    });

    test('metadata entries match the ONNX wire format', () {
      // field 14, length 16: key "comment" (7) and value "piper" (5).
      expect(onnxMetadataEntry('comment', 'piper'), [
        0x72, 16, 0x0a, 7, ...utf8.encode('comment'), 0x12, 5,
        ...utf8.encode('piper'),
      ]);
    });

    test('install writes tokens.txt, patches the model, fetches te_dict',
        () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final base = 'http://127.0.0.1:${server.port}';
      const model = 'te_IN-test-medium';
      final files = <String, List<int>>{
        '$model.onnx': utf8.encode('ONNXBYTES'),
        '$model.onnx.json': utf8.encode(jsonEncode({
          'audio': {'sample_rate': 22050},
          'num_speakers': 1,
          'phoneme_id_map': {
            '_': [0],
            '^': [1],
            ' ': [3],
          },
        })),
        'te_dict': utf8.encode('DICT'),
      };
      server.listen((req) async {
        final bytes = files[req.uri.pathSegments.last];
        if (bytes == null) {
          req.response.statusCode = 404;
        } else {
          req.response.add(bytes);
        }
        await req.response.close();
      });
      final root = await Directory.systemTemp.createTemp('te_voice');
      addTearDown(() async {
        await server.close(force: true);
        await root.delete(recursive: true);
      });

      // Redirect the pack's downloads to the local server by hand.
      final pack = VoicePack(
        id: 'te-test',
        model: VoiceModel.piper,
        sizeMb: 1,
        hfRepo: null,
        files: const [],
        rawPiper: true,
        espeakVoice: 'te',
        language: 'Telugu',
        espeakFiles: {'te_dict': '$base/te_dict'},
      );
      final store = VoiceStore.at(root, installEspeak: (dir) async {
        await dir.create(recursive: true);
        await File(p.join(dir.path, 'phontab')).writeAsString('x');
      });
      final dir = Directory(p.join(root.path, pack.id))..createSync(recursive: true);
      for (final name in ['$model.onnx', '$model.onnx.json']) {
        File(p.join(dir.path, name)).writeAsBytesSync(files[name]!);
      }
      final withFiles = VoicePack(
        id: pack.id,
        model: pack.model,
        sizeMb: 1,
        hfRepo: 'unused/repo',
        files: ['$model.onnx', '$model.onnx.json'],
        rawPiper: true,
        espeakVoice: 'te',
        language: 'Telugu',
        espeakFiles: pack.espeakFiles,
      );
      await store.install(withFiles, (_, _) {});

      expect(File(p.join(dir.path, 'tokens.txt')).readAsStringSync(),
          '_ 0\n^ 1\n  3\n');
      final bytes = File(p.join(dir.path, '$model.onnx')).readAsBytesSync();
      expect(utf8.decode(bytes.sublist(0, 9)), 'ONNXBYTES');
      final tail = latin1.decode(bytes);
      expect(tail, contains('piper'));
      expect(tail, contains('22050'));
      expect(File(p.join(root.path, 'espeak-ng-data', 'te_dict')).readAsStringSync(),
          'DICT');

      // Installing again must not append the metadata twice.
      await store.install(withFiles, (_, _) {});
      expect(File(p.join(dir.path, '$model.onnx')).readAsBytesSync().length,
          bytes.length);
    });
  });
}
