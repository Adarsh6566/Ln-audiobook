import 'dart:convert';
import 'dart:io';

import 'package:audiobook/services/disk_usage.dart';
import 'package:audiobook/services/settings.dart';
import 'package:audiobook/services/voice_service.dart';
import 'package:audiobook/tts/engines.dart';
import 'package:audiobook/tts/voice_catalog.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Engine grouping, the Kitten/Pocket catalog work, download failure and
/// retry, saved-voice compatibility and the voice list widget.
void main() {
  group('catalog', () {
    test('voice ids are unique and the original voices keep their ids', () {
      final ids = voiceCatalog.map((v) => v.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(
          ids,
          containsAll([
            'alan',
            'norman',
            'supertonic-m',
            'supertonic-f',
            'michael',
            'telugu-padmavathi',
            'telugu-maya',
            'telugu-venkatesh',
          ]));
      expect(defaultVoiceId, 'alan');
    });

    test('Alan still lives in the folder older installs used', () {
      expect(voiceById('alan').pack.id, 'vits-piper-en_GB-alan-medium');
      expect(voiceById('alan').speakerId, 0);
    });

    test('an unknown saved voice falls back to the default', () {
      expect(voiceById('gone-voice').id, 'alan');
    });

    test('pack ids never collide between different downloads', () {
      final byPack = <String, VoicePack>{};
      for (final v in voiceCatalog) {
        final seen = byPack.putIfAbsent(v.pack.id, () => v.pack);
        expect(seen.hfRepo, v.pack.hfRepo, reason: v.pack.id);
        expect(seen.files, v.pack.files, reason: v.pack.id);
      }
    });

    test('Kitten voices point at the repos checked on Hugging Face', () {
      final kitten = voiceCatalog
          .where((v) => v.pack.model == VoiceModel.kitten)
          .toList();
      expect(kitten, isNotEmpty);
      final repos = {for (final v in kitten) v.pack.hfRepo};
      expect(repos, {
        'csukuangfj2/kitten-nano-en-v0_8-int8',
        'csukuangfj2/kitten-mini-en-v0_8',
      });
      final nano = kitten.first.pack;
      expect(nano.files, ['model.int8.onnx', 'tokens.txt', 'voices.bin']);
      expect(nano.downloads.first.$2.toString(),
          'https://huggingface.co/csukuangfj2/kitten-nano-en-v0_8-int8/'
          'resolve/main/model.int8.onnx');
      // Not yet heard on a phone: the picker must say so.
      expect(kitten.every((v) => !v.phoneChecked), isTrue);
      expect(voiceById('alan').phoneChecked, isTrue);
    });

    test('Kitten speakers within the model are valid rows', () {
      for (final v in voiceCatalog.where((v) => v.pack.model == VoiceModel.kitten)) {
        expect(v.speakerId, inInclusiveRange(0, 7), reason: v.id);
      }
    });
  });

  group('engine grouping', () {
    test('groups follow Piper, Kitten, Kokoro, Supertonic order', () {
      final groups = groupByEngine(voiceCatalog);
      expect(groups.map((g) => g.$1), [
        VoiceEngine.piper,
        VoiceEngine.kitten,
        VoiceEngine.kokoro,
        VoiceEngine.supertonic,
      ]);
      final piper = groups.first.$2.map((v) => v.id);
      expect(piper, containsAll(['alan', 'norman', 'telugu-maya']));
      expect(groups[2].$2.single.id, 'michael');
      expect(groups[3].$2.map((v) => v.id), ['supertonic-m', 'supertonic-f']);
    });

    test('every voice lands in exactly one group', () {
      final all = [for (final g in groupByEngine(voiceCatalog)) ...g.$2];
      expect(all.length, voiceCatalog.length);
    });

    test('Pocket has no preset voice and its group appears only with clones',
        () {
      expect(pocketVoicesEnabled, isTrue);
      expect(voiceCatalog.any((v) => v.pack.model == VoiceModel.pocket), isFalse);
      expect(groupByEngine(voiceCatalog).any((g) => g.$1 == VoiceEngine.pocket),
          isFalse);
      final clone = Voice(
        id: 'clone-abc12345-0123456789ab',
        name: 'Mum',
        description: '',
        pack: pocketPack,
        referencePath: 'x.wav',
      );
      final groups = groupByEngine([...voiceCatalog, clone]);
      expect(groups.last.$1, VoiceEngine.pocket);
      expect(groups.last.$2.single.name, 'Mum');
      // Existing groups and their order are untouched.
      expect([for (final g in groups.take(groups.length - 1)) g.$1],
          [for (final g in groupByEngine(voiceCatalog)) g.$1]);
    });

    test('language names', () {
      expect(languageName('en'), 'English');
      expect(languageName('te'), 'Telugu');
      expect(languageName('xx'), 'xx');
    });
  });

  group('locating model files', () {
    late Directory root;
    setUp(() async => root = await Directory.systemTemp.createTemp('engines'));
    tearDown(() => root.delete(recursive: true));

    Future<void> touch(String pack, List<String> names) async {
      for (final n in names) {
        await File(p.join(root.path, pack, n)).create(recursive: true);
      }
    }

    test('Kitten: model, voices, tokens and shared pronunciation data', () async {
      final v = voiceById('kitten-nano-wren');
      await touch(v.pack.id, v.pack.files);
      final files = await VoiceStore.at(root).locate(v);
      expect(files.model, VoiceModel.kitten);
      expect(p.basename(files.paths['model']!), 'model.int8.onnx');
      expect(files.speakerId, 7);
      expect(files.paths['dataDir'], p.join(root.path, 'espeak-ng-data'));
    });

    test('Kitten Mini uses model.onnx', () async {
      final v = voiceById('kitten-mini-finn');
      await touch(v.pack.id, v.pack.files);
      final files = await VoiceStore.at(root).locate(v);
      expect(p.basename(files.paths['model']!), 'model.onnx');
    });

    test('Pocket: all five models, vocab files and the reference clip', () async {
      const pack = VoicePack(id: 'pocket-test', model: VoiceModel.pocket, sizeMb: 1);
      await touch(pack.id, [
        'lm_flow.int8.onnx',
        'lm_main.int8.onnx',
        'encoder.onnx',
        'decoder.int8.onnx',
        'text_conditioner.onnx',
        'vocab.json',
        'token_scores.json',
        'test_wavs/bria.wav',
      ]);
      final plain = await VoiceStore.at(root).locate(
          const Voice(id: 'p', name: 'p', description: '', pack: pack));
      expect(plain.paths.keys, containsAll(['lmFlow', 'lmMain', 'encoder',
        'decoder', 'textConditioner', 'vocabJson', 'tokenScoresJson']));
      expect(plain.paths.containsKey('reference'), isFalse);
      expect(pack.needsEspeak, isFalse);

      final cloned = await VoiceStore.at(root).locate(const Voice(
          id: 'p', name: 'p', description: '', pack: pack,
          referenceFile: 'bria.wav'));
      expect(p.basename(cloned.paths['reference']!), 'bria.wav');
    });

    test('a Pocket pack with a missing file says which one', () async {
      const pack = VoicePack(id: 'pocket-bad', model: VoiceModel.pocket, sizeMb: 1);
      await touch(pack.id, ['lm_flow.int8.onnx']);
      await expectLater(
          VoiceStore.at(root).locate(
              const Voice(id: 'p', name: 'p', description: '', pack: pack)),
          throwsA(predicate((e) => '$e'.contains('lm_main'))));
    });
  });

  group('downloads: failure, retry, invalid model', () {
    late Directory root;
    late HttpServer server;
    final bodies = <String, List<int>>{};
    final failing = <String>{};

    setUp(() async {
      root = await Directory.systemTemp.createTemp('engine_dl');
      bodies
        ..clear()
        ..addAll({
          'model.int8.onnx': List.filled(4000, 7),
          'tokens.txt': List.filled(50, 65),
          'voices.bin': List.filled(300, 3),
        });
      failing.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        final name = req.uri.pathSegments.last;
        final res = req.response;
        final body = bodies[name];
        if (body == null || failing.contains(name)) {
          res.statusCode = body == null ? 404 : 503;
          await res.close();
          return;
        }
        res.contentLength = body.length;
        if (req.method != 'HEAD') res.add(body);
        await res.close();
      });
    });
    tearDown(() async {
      await server.close(force: true);
      await root.delete(recursive: true);
    });

    VoicePack pack() => _LocalPack(
        server.port,
        const VoicePack(
          id: 'kitten-test',
          model: VoiceModel.kitten,
          sizeMb: 1,
          hfRepo: 'unused',
          files: ['model.int8.onnx', 'tokens.txt', 'voices.bin'],
        ));

    VoiceStore store() => VoiceStore.at(root, installEspeak: (d) async {
          await File(p.join(d.path, 'phontab')).create(recursive: true);
        });

    Future<VoiceService> service() async => VoiceService(
        store(), await Settings.load(root, secure: const FlutterSecureStorage()));

    test('a server error reports a failure that Retry then clears', () async {
      final svc = await service();
      final v = Voice(id: 'kt#0', name: 'kt', description: '', pack: pack());
      failing.add('voices.bin');
      await svc.install(v);
      expect(svc.error, contains('Voice download failed'));
      expect(svc.failedPackId, 'kitten-test');
      expect(svc.isInstalled(v), isFalse);
      expect(svc.installing, isEmpty);

      failing.clear(); // the network came back; the row's Retry button
      await svc.install(v);
      expect(svc.error, isNull);
      expect(svc.failedPackId, isNull);
      expect(svc.isInstalled(v), isTrue);
      // Files that already arrived were kept, not fetched again.
      expect(File(p.join(root.path, 'kitten-test', 'model.int8.onnx')).lengthSync(), 4000);
    });

    test('a missing file (404) fails without leaving a marker', () async {
      final svc = await service();
      bodies.remove('tokens.txt');
      final v = Voice(id: 'kt#0', name: 'kt', description: '', pack: pack());
      await svc.install(v);
      expect(svc.failedPackId, 'kitten-test');
      expect(await store().isInstalled(v.pack), isFalse);
    });

    test('a web page served as the model is rejected and deleted', () async {
      final svc = await service();
      bodies['model.int8.onnx'] = utf8.encode('<!DOCTYPE html><html>Sign in</html>');
      final v = Voice(id: 'kt#0', name: 'kt', description: '', pack: pack());
      await svc.install(v);
      expect(svc.error, contains('not a voice model'));
      expect(svc.isInstalled(v), isFalse);
      expect(File(p.join(root.path, 'kitten-test', 'model.int8.onnx')).existsSync(),
          isFalse);
      // Fixed upstream: the retry fetches the real model.
      bodies['model.int8.onnx'] = List.filled(4000, 7);
      await svc.install(v);
      expect(svc.isInstalled(v), isTrue);
    });

    test('looksLikeText tells protobuf from text', () {
      expect(looksLikeText(utf8.encode('version https://git-lfs.github.com/spec/v1')), isTrue);
      expect(looksLikeText([0x08, 0x08, 0x12, 0x00]), isFalse);
      expect(looksLikeText(const []), isFalse);
    });

    test('delete removes the files and the size reads zero', () async {
      final svc = await service();
      final v = Voice(id: 'kt#0', name: 'kt', description: '', pack: pack());
      await svc.install(v);
      expect(await svc.bytesOn(v), greaterThan(4000));
      await svc.remove(v);
      expect(svc.isInstalled(v), isFalse);
      expect(await svc.bytesOn(v), 0);
    });

    test('downloadsBytes counts a pack shared by several voices once',
        () async {
      final svc = await service();
      // Finn and Wren are catalog voices that share one Kitten Nano pack.
      final nano = voiceById('kitten-nano-finn').pack;
      final local = _LocalPack(server.port, nano);
      await svc.install(Voice(id: 'x', name: 'x', description: '', pack: local));
      await svc.init();
      expect(svc.installedPackCount, 1);
      final one = await svc.bytesOn(voiceById('kitten-nano-wren'));

      expect(one, greaterThan(4000));
      expect(await svc.downloadsBytes(), one);
    });
  });

  group('settings compatibility', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('settings_eng'));
    tearDown(() => dir.delete(recursive: true));

    Future<Settings> open() =>
        Settings.load(dir, secure: const FlutterSecureStorage());

    test('a saved Alan voice still resolves', () async {
      await File('${dir.path}/settings.json')
          .writeAsString(jsonEncode({'voiceId': 'alan', 'speed': 1.1}));
      expect((await open()).voice.id, 'alan');
    });

    test('a Kitten choice persists across a restart', () async {
      final s = await open();
      await s.update(voiceId: 'kitten-nano-finn');
      final again = await open();
      expect(again.voice.id, 'kitten-nano-finn');
      expect(engineOfVoice(again.voice), VoiceEngine.kitten);
    });

    test('a voice id from a newer/other build falls back to Alan', () async {
      await File('${dir.path}/settings.json')
          .writeAsString(jsonEncode({'voiceId': 'pocket-someone'}));
      expect((await open()).voice.id, 'alan');
    });
  });

  group('storage helpers', () {
    test('formatBytes', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(2048), '2 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(formatBytes(150 * 1024 * 1024), '150 MB');
      expect(formatBytes(3 * 1024 * 1024 * 1024), '3.0 GB');
    });

    test('directoryBytes sums nested files and tolerates a missing folder', () async {
      final d = await Directory.systemTemp.createTemp('du');
      addTearDown(() => d.delete(recursive: true));
      expect(await directoryBytes(Directory(p.join(d.path, 'nope'))), 0);
      await File(p.join(d.path, 'a.bin')).writeAsBytes(List.filled(10, 1));
      await File(p.join(d.path, 'x', 'b.bin')).create(recursive: true);
      await File(p.join(d.path, 'x', 'b.bin')).writeAsBytes(List.filled(5, 1));
      expect(await directoryBytes(d), 15);
    });
  });
}

/// A pack whose downloads come from the local fake server.
class _LocalPack extends VoicePack {
  final int port;

  _LocalPack(this.port, VoicePack base)
      : super(
          id: base.id,
          model: base.model,
          sizeMb: base.sizeMb,
          hfRepo: base.hfRepo,
          files: base.files,
        );

  @override
  List<(String, Uri)> get downloads => [
        for (final f in files) (f, Uri.parse('http://127.0.0.1:$port/$f'))
      ];
}
