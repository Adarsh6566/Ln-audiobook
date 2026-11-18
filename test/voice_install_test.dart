import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:audiobook/tts/custom_voice.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Serves files over HTTP, honouring Range requests like GitHub and
/// Hugging Face do.
class _FakeServer {
  final Map<String, List<int>> files;
  late final HttpServer server;
  int bodyBytesServed = 0;
  final rangeHeaders = <String?>[];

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
      res.contentLength = bytes.length - start;
      final body = bytes.sublist(start);
      bodyBytesServed += body.length;
      res.add(body);
      await res.close();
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
