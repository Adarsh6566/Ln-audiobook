import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:audiobook/services/settings.dart';
import 'package:audiobook/services/voice_service.dart';
import 'package:audiobook/tts/custom_voice.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

/// Serves files over HTTP, honouring Range requests like GitHub and
/// Hugging Face do.
class _FakeServer {
  final Map<String, List<int>> files;
  late final HttpServer server;
  int bodyBytesServed = 0;
  final rangeHeaders = <String?>[];

  /// Truncate the next response for [name] to N bytes while still
  /// advertising the full length (simulates a cut connection). One-shot.
  final truncateOnce = <String, int>{};

  /// Drip-feed [name] in small chunks (simulates a slow connection).
  final slow = <String>{};

  _FakeServer(this.files);

  Uri url(String name) => Uri.parse('http://127.0.0.1:${server.port}/$name');

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final bytes = files[req.uri.pathSegments.last];
      final res = req.response;
      if (bytes == null) {
        res.statusCode = 404;
        await res.close();
        return;
      }
      final range = req.headers.value('range');
      rangeHeaders.add(range);
      var start = 0;
      if (range != null) {
        start = int.parse(range.replaceFirst('bytes=', '').split('-').first);
        if (start >= bytes.length) {
          res.statusCode = 416;
          await res.close();
          return;
        }
        res.statusCode = 206;
        res.headers.set('content-range',
            'bytes $start-${bytes.length - 1}/${bytes.length}');
      }
      var body = bytes.sublist(start);
      final cap = truncateOnce.remove(req.uri.pathSegments.last);
      final truncated = cap != null && body.length > cap;
      if (truncated) body = body.sublist(0, cap!);
      // Always declare the real length: a short body is then observably
      // wrong however the connection ends.
      res.contentLength = bytes.length - start;
      if (req.method != 'HEAD') bodyBytesServed += body.length;
      try {
        if (req.method == 'HEAD') {
          await res.close();
          return;
        }
        if (truncated) {
          // Simulate a cut connection: flush what arrived, then close
          // (which fails here exactly as a CDN cut does server-side).
          // The client must see bytes followed by an error.
          res.add(body);
          await res.flush();
          await Future.delayed(const Duration(milliseconds: 100));
        } else if (slow.contains(req.uri.pathSegments.last)) {
          var offset = 0;
          while (offset < body.length) {
            final end =
                offset + 512 > body.length ? body.length : offset + 512;
            res.add(body.sublist(offset, end));
            offset = end;
            await Future.delayed(const Duration(milliseconds: 50));
          }
        } else {
          res.add(body);
        }
        await res.close();
      } catch (_) {
        // Client went away (cancelled download) or the body was short
        // (truncated download): a real cut connection looks like this.
      }
    });
  }

  Future<void> stop() => server.close(force: true);
}

/// A tiny stand-in for the original Kokoro archive, same layout.
List<int> _fakeKokoroArchive() {
  final tar = Archive();
  const dir = 'kokoro-fake';
  for (final (name, content) in [
    ('model.int8.onnx', 'onnx'),
    ('voices.bin', 'voices'),
    ('tokens.txt', 'tokens'),
    ('lexicon-us-en.txt', 'lexicon'),
    ('espeak-ng-data/phontab', 'phon'),
  ]) {
    tar.addFile(ArchiveFile.string('$dir/$name', content));
  }
  return BZip2Encoder().encodeBytes(TarEncoder().encodeBytes(tar));
}

Voice _voice(VoicePack pack) =>
    Voice(id: 'v', name: 'v', description: '', pack: pack, speakerId: 16);

void main() {
  late Directory root;
  late _FakeServer server;
  final archiveBytes = _fakeKokoroArchive();
  late VoicePack archivePack;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('voice_install_test');
    server = _FakeServer({
      'kokoro.tar.bz2': archiveBytes,
      'en_GB-test.onnx': List.filled(5000, 1),
      'tokens.txt': List.filled(100, 2),
    });
    await server.start();
    archivePack = VoicePack(
        id: 'kokoro-fake',
        model: VoiceModel.kokoro,
        sizeMb: 1,
        archiveUrl: server.url('kokoro.tar.bz2'));
  });

  tearDown(() async {
    await server.stop();
    await root.delete(recursive: true);
  });

  test('installs even when the progress callback holds unsendable objects',
      () async {
    // Reproduces the v0.1 crash: the UI's callback captured the AudioPlayer,
    // which cannot cross isolates. A ReceivePort is unsendable in the same way.
    final unsendable = ReceivePort();
    final stages = <InstallStage>[];
    final store = VoiceStore.at(root);

    await store.install(archivePack, (stage, _) {
      unsendable.hashCode;
      stages.add(stage);
    });
    unsendable.close();

    expect(await store.isInstalled(archivePack), isTrue);
    expect(stages.last, InstallStage.done);
    final files = await store.locate(_voice(archivePack));
    expect(files.model, VoiceModel.kokoro);
    expect(p.basename(files.paths['model']!), 'model.int8.onnx');
    expect(p.basename(files.paths['lexicon']!), 'lexicon-us-en.txt');
    expect(files.speakerId, 16);
    expect(File(p.join(root.path, 'kokoro-fake.tar.bz2')).existsSync(), isFalse);
  });

  test('resumes a partial archive download with a Range request', () async {
    final half = archiveBytes.length ~/ 2;
    await File(p.join(root.path, 'kokoro-fake.tar.bz2.part'))
        .writeAsBytes(archiveBytes.sublist(0, half));
    final store = VoiceStore.at(root);
    await store.install(archivePack, (_, _) {});
    expect(server.rangeHeaders, ['bytes=$half-']);
    expect(server.bodyBytesServed, archiveBytes.length - half);
    expect(await store.isInstalled(archivePack), isTrue);
  });

  test('reuses a finished v0.1 download instead of fetching again', () async {
    await File(p.join(root.path, 'kokoro-fake.download'))
        .writeAsBytes(archiveBytes);
    final store = VoiceStore.at(root);
    await store.install(archivePack, (_, _) {});
    expect(server.bodyBytesServed, 0);
    expect(await store.isInstalled(archivePack), isTrue);
  });

  test('a corrupt archive is deleted so the next attempt starts clean',
      () async {
    final bad = File(p.join(root.path, 'kokoro-fake.tar.bz2'));
    await bad.writeAsBytes(List.filled(500, 7));
    final store = VoiceStore.at(root);
    await expectLater(store.install(archivePack, (_, _) {}), throwsA(anything));
    expect(bad.existsSync(), isFalse);
    await store.install(archivePack, (_, _) {});
    expect(await store.isInstalled(archivePack), isTrue);
  });

  group('file-by-file (Hugging Face) voices', () {
    VoicePack piperPack() => VoicePack(
          id: 'vits-piper-test',
          model: VoiceModel.piper,
          sizeMb: 1,
          hfRepo: 'unused',
          files: const ['en_GB-test.onnx', 'tokens.txt'],
        );

    test('downloads each file and installs the bundled pronunciation data',
        () async {
      var espeakInstalls = 0;
      final store = VoiceStore.at(root, installEspeak: (dir) async {
        espeakInstalls++;
        await File(p.join(dir.path, 'phontab')).create(recursive: true);
      });
      final pack = piperPack();
      // Point the downloads at the fake server.
      final local = _LocalPack(pack, server);

      await store.install(local, (_, _) {});
      expect(await store.isInstalled(local), isTrue);
      expect(espeakInstalls, 1);
      final files = await store.locate(_voice(local));
      expect(p.basename(files.paths['model']!), 'en_GB-test.onnx');
      expect(files.paths['dataDir'], p.join(root.path, 'espeak-ng-data'));
      expect(files.tuning['noiseScale'], 0.667);

      // A second Piper voice reuses the shared pronunciation data.
      await store.install(_LocalPack(pack, server, id: 'other'), (_, _) {});
      expect(espeakInstalls, 1);
    });

    test('a half-downloaded file resumes where it stopped', () async {
      final store = VoiceStore.at(root, installEspeak: (dir) async {
        await File(p.join(dir.path, 'phontab')).create(recursive: true);
      });
      final local = _LocalPack(piperPack(), server);
      final dir = Directory(p.join(root.path, local.id))..createSync(recursive: true);
      File(p.join(dir.path, 'en_GB-test.onnx.part'))
          .writeAsBytesSync(List.filled(2000, 1));
      await store.install(local, (_, _) {});
      expect(server.rangeHeaders, contains('bytes=2000-'));
      expect(File(p.join(dir.path, 'en_GB-test.onnx')).lengthSync(), 5000);
    });

    test('a truncated download fails loudly and resumes on retry', () async {
      // The fake server buffers like the real one in the common case:
      // nothing is delivered until the response completes, so a cut
      // connection surfaces as an error and the assertions below only
      // cover control flow, not partial byte counts.
      final store = VoiceStore.at(root, installEspeak: (dir) async {
        await File(p.join(dir.path, 'phontab')).create(recursive: true);
      });
      final local = _LocalPack(piperPack(), server);
      server.truncateOnce['en_GB-test.onnx'] = 1000;
      await expectLater(
          store.install(local, (_, _) {}), throwsA(isA<StateError>()));
      expect(await store.isInstalled(local), isFalse);

      // Retrying re-downloads from scratch and completes.
      await store.install(local, (_, _) {});
      expect(await store.isInstalled(local), isTrue);
      final done = File(p.join(root.path, local.id, 'en_GB-test.onnx'));
      expect(await done.length(), 5000);
    });

    test('a corrupt file is refetched instead of trusted', () async {
      final store = VoiceStore.at(root, installEspeak: (dir) async {
        await File(p.join(dir.path, 'phontab')).create(recursive: true);
      });
      final local = _LocalPack(piperPack(), server);
      await store.install(local, (_, _) {});
      final before = server.bodyBytesServed;
      final onnx = File(p.join(root.path, local.id, 'en_GB-test.onnx'));
      await onnx.writeAsBytes(List.filled(100, 9)); // truncated/corrupt
      expect(await store.verify(local), isFalse);
      await store.install(local, (_, _) {});
      // Only the corrupt file was fetched again (5000), not tokens (100).
      expect(server.bodyBytesServed - before, 5000);
      expect(await store.verify(local), isTrue);
    });

    test('a cancelled download reports nothing and leaves no marker',
        () async {
      server.slow.add('en_GB-test.onnx');
      final store = VoiceStore.at(root, installEspeak: (dir) async {
        await File(p.join(dir.path, 'phontab')).create(recursive: true);
      });
      final local = _LocalPack(piperPack(), server);
      final cancel = InstallCancel();
      final done = store.install(local, (_, _) {}, cancel: cancel);
      // Cancel lands mid-download (the server drips for ~500 ms); the
      // in-flight install aborts on its next chunk check.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      cancel.cancel();
      await expectLater(done, throwsA(isA<InstallCancelledError>()));
      expect(await store.isInstalled(local), isFalse);
    });

    test('a pre-cancelled install does nothing', () async {
      final store = VoiceStore.at(root);
      final local = _LocalPack(piperPack(), server);
      final cancel = InstallCancel()..cancel();
      await expectLater(store.install(local, (_, _) {}, cancel: cancel),
          throwsA(isA<InstallCancelledError>()));
      expect(await store.isInstalled(local), isFalse);
    });

    test('legacy timestamp markers are adopted when valid', () async {
      final store = VoiceStore.at(root, installEspeak: (dir) async {
        await File(p.join(dir.path, 'phontab')).create(recursive: true);
      });
      final local = _LocalPack(piperPack(), server);
      await store.install(local, (_, _) {});
      // Pretend this came from an older version: content-free marker.
      await File(p.join(root.path, local.id, '.installed'))
          .writeAsString('2024-01-01T00:00:00.000');
      expect(await store.verify(local), isTrue);
      // ...adopted as a real manifest with sizes.
      final marker = jsonDecode(await File(
              p.join(root.path, local.id, '.installed'))
          .readAsString()) as Map;
      expect(marker['v'], 1);
      expect((marker['files'] as Map)['en_GB-test.onnx'], 5000);
    });

    test('a legacy marker with missing files is dropped', () async {
      final store = VoiceStore.at(root, installEspeak: (dir) async {
        await File(p.join(dir.path, 'phontab')).create(recursive: true);
      });
      final local = _LocalPack(piperPack(), server);
      await store.install(local, (_, _) {});
      await File(p.join(root.path, local.id, 'en_GB-test.onnx')).delete();
      await File(p.join(root.path, local.id, '.installed'))
          .writeAsString('2024-01-01T00:00:00.000');
      expect(await store.verify(local), isFalse);
      expect(
          await File(p.join(root.path, local.id, '.installed')).exists(),
          isFalse);
    });

    test('an empty pronunciation dict fails loudly instead of installing',
        () async {
      server.files['te_dict'] = [];
      final pack = VoicePack(
          id: 'te-test',
          model: VoiceModel.piper,
          sizeMb: 1,
          hfRepo: 'unused',
          files: const ['en_GB-test.onnx'],
          espeakFiles: {'te_dict': server.url('te_dict').toString()});
      final store = VoiceStore.at(root, installEspeak: (dir) async {
        await File(p.join(dir.path, 'phontab')).create(recursive: true);
      });
      final local = _LocalPack(pack, server);
      await expectLater(store.install(local, (_, _) {}),
          throwsA(isA<StateError>()));
      expect(await store.isInstalled(local), isFalse);
    });
  });

  group('voices from a Hugging Face link', () {
    test('repo names are read from links or typed directly', () {
      expect(parseHfRepo('https://huggingface.co/csukuangfj/vits-piper-en_US-ryan-medium/tree/main'),
          'csukuangfj/vits-piper-en_US-ryan-medium');
      expect(parseHfRepo('csukuangfj/kitten-nano'), 'csukuangfj/kitten-nano');
      expect(parseHfRepo('not a link'), isNull);
    });

    test('the model type is detected from the file list', () {
      List<(String, int)> l(List<String> n) => [for (final x in n) (x, 1024 * 1024)];
      expect(detectVoicePack('a/b', l(['en_US-x.onnx', 'en_US-x.onnx.json', 'tokens.txt', 'espeak-ng-data/en_dict'])).model,
          VoiceModel.piper);
      expect(detectVoicePack('a/b', l(['model.onnx', 'voices.bin', 'tokens.txt'])).model,
          VoiceModel.kitten);
      expect(detectVoicePack('a/b', l(['model.int8.onnx', 'voices.bin', 'tokens.txt', 'lexicon-us-en.txt'])).model,
          VoiceModel.kokoro);
      final st = detectVoicePack('a/b', l([
        'duration_predictor.int8.onnx', 'text_encoder.int8.onnx', 'vector_estimator.int8.onnx',
        'vocoder.int8.onnx', 'tts.json', 'unicode_indexer.bin', 'voice.bin', 'README.md']));
      expect(st.model, VoiceModel.supertonic);
      expect(st.files, hasLength(7));
      expect(st.sizeMb, 7);
      expect(() => detectVoicePack('a/b', l(['README.md'])),
          throwsA(isA<CustomVoiceError>()));
    });

    test('custom voices survive a round trip through settings JSON', () {
      final v = Voice(
          id: 'hf-a--b#2',
          name: 'Mine',
          description: '',
          speakerId: 2,
          pack: const VoicePack(
              id: 'hf-a--b', model: VoiceModel.kitten, sizeMb: 40,
              hfRepo: 'a/b', files: ['model.onnx', 'voices.bin', 'tokens.txt']));
      final back = voiceFromJson(voiceToJson(v));
      expect((back.id, back.name, back.speakerId, back.pack.model),
          (v.id, v.name, 2, VoiceModel.kitten));
      expect(back.pack.files, v.pack.files);
    });

    test('a full custom voice round-trips every field', () {
      const pack = VoicePack(
        id: 'hf-x--y', model: VoiceModel.piper, sizeMb: 120,
        hfRepo: 'x/y', hfPath: 'te/te_IN/medium/medium',
        files: ['te_IN-x-medium.onnx', 'te_IN-x-medium.onnx.json'],
        rawPiper: true, espeakVoice: 'te', language: 'Telugu',
        espeakFiles: const {'te_dict': 'https://x/te_dict'},
      );
      const v = Voice(
          id: 'hf-x--y#3', name: 'Custom', description: 'd', speakerId: 3,
          noiseScale: 0.5, noiseScaleW: 0.9, steps: 7, lang: 'te',
          pack: pack);
      final back = voiceFromJson(voiceToJson(v) as Map<String, dynamic>);
      expect(back.id, v.id);
      expect(back.name, v.name);
      expect(back.speakerId, 3);
      expect(back.noiseScale, 0.5);
      expect(back.noiseScaleW, 0.9);
      expect(back.steps, 7);
      expect(back.lang, 'te');
      expect(back.pack.id, pack.id);
      expect(back.pack.model, VoiceModel.piper);
      expect(back.pack.sizeMb, 120);
      expect(back.pack.hfRepo, 'x/y');
      expect(back.pack.hfPath, 'te/te_IN/medium/medium');
      expect(back.pack.files, pack.files);
      expect(back.pack.rawPiper, isTrue);
      expect(back.pack.espeakVoice, 'te');
      expect(back.pack.language, 'Telugu');
      expect(back.pack.espeakFiles, {'te_dict': 'https://x/te_dict'});
    });

    test('old custom-voice saves load with defaults', () {
      final back = voiceFromJson({
        'id': 'x#0',
        'name': 'Old',
        'speakerId': 1,
        'pack': {
          'id': 'hf-old', 'model': 'piper', 'sizeMb': 61,
          'hfRepo': 'o/n', 'files': ['a.onnx'],
        },
      });
      expect(back.noiseScale, 0.667);
      expect(back.noiseScaleW, 0.8);
      expect(back.steps, 5);
      expect(back.lang, 'en');
      expect(back.pack.hfPath, '');
      expect(back.pack.rawPiper, isFalse);
      expect(back.pack.espeakVoice, 'en-us');
      expect(back.pack.language, 'English');
      expect(back.pack.espeakFiles, isEmpty);
      // Unknown model names fall back instead of throwing.
      final broken = voiceFromJson({
        'id': 'y#0', 'name': 'Bad', 'speakerId': 0,
        'pack': {
          'id': 'p', 'model': 'bogus', 'sizeMb': 1,
          'hfRepo': 'o/n', 'files': [],
        },
      });
      expect(broken.pack.model, VoiceModel.piper);
    });

    test('voices in a subfolder are found with their path', () {
      List<(String, int)> l(List<String> n) =>
          [for (final x in n) (x, 1024 * 1024)];
      // Root has nothing usable; the voice lives one folder down.
      final listing = l([
        'README.md',
        'te/te_IN/maya/medium/te_IN-maya-medium.onnx',
        'te/te_IN/maya/medium/te_IN-maya-medium.onnx.json',
      ]);
      expect(
          () => detectVoicePack('o/n', listing), throwsA(isA<CustomVoiceError>()));
      final pack = detectVoicePackAnywhere('o/n', listing);
      expect(pack.hfPath, 'te/te_IN/maya/medium');
      expect(pack.rawPiper, isTrue);
      expect(pack.espeakVoice, 'te');
      expect(pack.files,
          ['te/te_IN/maya/medium/te_IN-maya-medium.onnx', 'te/te_IN/maya/medium/te_IN-maya-medium.onnx.json']);
    });

    test('raw Piper repos are detected, incl. Telugu ones', () {
      List<(String, int)> l(List<String> n) =>
          [for (final x in n) (x, 1024 * 1024)];
      final en = detectVoicePack('o/n',
          l(['en_US-ryan-medium.onnx', 'en_US-ryan-medium.onnx.json']));
      expect(en.rawPiper, isTrue);
      expect(en.espeakVoice, 'en-us');
      expect(en.espeakFiles, isEmpty);

      final te = detectVoicePack('o/n',
          l(['te_IN-venkatesh-medium.onnx', 'te_IN-venkatesh-medium.onnx.json']));
      expect(te.rawPiper, isTrue);
      expect(te.espeakVoice, 'te');
      expect(te.language, 'Telugu');
      expect(te.espeakFiles.keys, ['te_dict']);
    });

    test('repo listing falls back from main to master', () async {
      String branchOf(http.BaseRequest r) =>
          RegExp(r'/tree/([^?]+)').firstMatch(r.url.path)!.group(1)!;
      final client = MockClient((request) async {
        if (branchOf(request) == 'main') {
          return http.Response('Not found', 404);
        }
        return http.Response(
            jsonEncode([
              {'type': 'file', 'path': 'a.onnx', 'size': 100},
              {'type': 'file', 'path': 'a.onnx.json', 'size': 10},
            ]),
            200);
      });
      final listing =
          await listHfRepo('o/n', client: client);
      expect(listing, [('a.onnx', 100), ('a.onnx.json', 10)]);
    });

    test('a gated repo says so instead of failing cryptically', () async {
      final client = MockClient((_) async => http.Response('forbidden', 403));
      await expectLater(
          listHfRepo('o/n', client: client),
          throwsA(predicate((e) =>
              e is CustomVoiceError && '$e'.contains('gated'))));
    });
  });

  group('service-level install control', () {
    Voice _svcVoice(VoicePack pack) => Voice(
        id: '${pack.id}#0', name: 'v', description: '', pack: pack);

    VoicePack _svcPack() => VoicePack(
        id: 'vits-piper-test',
        model: VoiceModel.piper,
        sizeMb: 1,
        hfRepo: 'unused',
        files: const ['en_GB-test.onnx', 'tokens.txt']);

    Future<VoiceService> _service(VoiceStore store) async =>
        VoiceService(store, await Settings.load(root));

    test('cancelling reports nothing and keeps the partial file', () async {
      server.slow.add('en_GB-test.onnx');
      final store = VoiceStore.at(root, installEspeak: (dir) async {
        await File(p.join(dir.path, 'phontab')).create(recursive: true);
      });
      final local = _LocalPack(_svcPack(), server);
      final service = await _service(store);
      final done = service.install(_svcVoice(local));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      service.cancelInstall(local);
      await done; // completes silently: no throw, no error state
      expect(service.installing, isEmpty);
      expect(service.error, isNull);
      expect(await store.isInstalled(local), isFalse);
      final partial =
          File(p.join(root.path, local.id, 'en_GB-test.onnx.part'));
      expect(await partial.exists(), isTrue);
    });

    test('removing mid-install leaves no error and no marker', () async {
      server.slow.add('en_GB-test.onnx');
      final store = VoiceStore.at(root, installEspeak: (dir) async {
        await File(p.join(dir.path, 'phontab')).create(recursive: true);
      });
      final local = _LocalPack(_svcPack(), server);
      final service = await _service(store);
      final v = _svcVoice(local);
      final done = service.install(v);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await service.remove(v);
      await done; // must not throw or set an error
      expect(service.error, isNull);
      expect(await store.isInstalled(local), isFalse);
      expect(
          Directory(p.join(root.path, local.id)).existsSync(), isFalse);
    });
  });
}

/// A pack whose file downloads come from the fake server.
class _LocalPack extends VoicePack {
  final _FakeServer server;

  _LocalPack(VoicePack base, this.server, {String? id})
      : super(
          id: id ?? base.id,
          model: base.model,
          sizeMb: base.sizeMb,
          hfRepo: base.hfRepo,
          files: base.files,
        );

  @override
  List<(String, Uri)> get downloads =>
      [for (final f in files) (f, server.url(f))];
}
