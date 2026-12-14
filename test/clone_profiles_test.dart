import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audiobook/audio/voice_sample.dart';
import 'package:audiobook/tts/clone_profiles.dart';
import 'package:audiobook/tts/voice_catalog.dart';
import 'package:audiobook/tts/voice_pack.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/wav_gen.dart';

PreparedSample clip({int seed = 1, double level = 0.5}) => prepare(
    DecodedAudio(speechLike(seconds: 12, seed: seed, level: level), 24000, 1));

void main() {
  late Directory tmp;
  late CloneProfileStore store;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('clones');
    store = CloneProfileStore(Directory(p.join(tmp.path, 'voice_clones')),
        random: math.Random(7));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('nothing on disk is an empty list', () async {
    expect(await store.load(), isEmpty);
  });

  test('create, reload, rename and delete', () async {
    final made = await store.create('  My   voice ', clip());
    expect(made.name, 'My voice');
    expect(made.usable, isTrue);
    expect(made.seconds, closeTo(12, 1));

    var all = await store.load();
    expect(all.single.id, made.id);
    expect(all.single.hash, made.hash);
    expect(all.single.usable, isTrue);

    final renamed = await store.rename(made.id, 'Narrator');
    expect(renamed.voiceId, made.voiceId, reason: 'a label is not a new voice');
    all = await store.load();
    expect(all.single.name, 'Narrator');

    await store.delete(made.id);
    expect(await store.load(), isEmpty);
    expect(Directory(p.join(store.root.path, made.id)).existsSync(), isFalse);
    await store.delete(made.id); // deleting twice is harmless
  });

  test('names are validated: empty, long, duplicate (any case)', () async {
    await store.create('Anna', clip());
    expect(() => store.create('   ', clip(seed: 2)),
        throwsA(isA<CloneProfileError>()));
    expect(() => store.create('x' * 41, clip(seed: 2)),
        throwsA(isA<CloneProfileError>()));
    expect(() => store.create('anna', clip(seed: 2)),
        throwsA(isA<CloneProfileError>()));
    final b = await store.create('Ben', clip(seed: 2));
    expect(() => store.rename(b.id, 'ANNA'), throwsA(isA<CloneProfileError>()));
    // Renaming to its own name (different case) is fine.
    expect((await store.rename(b.id, 'ben')).name, 'ben');
    expect(await store.load(), hasLength(2));
    expect(() => store.rename('nope', 'Z'), throwsA(isA<CloneProfileError>()));
  });

  test('voice ids never collide with presets and change with the clip', () async {
    final a = await store.create('A', clip(seed: 1));
    final b = await store.create('B', clip(seed: 2, level: 0.3));
    expect(isCloneVoiceId(a.voiceId), isTrue);
    expect(voiceCatalog.map((v) => v.id), isNot(contains(a.voiceId)));
    expect(a.voiceId, isNot(b.voiceId));
    expect(a.voiceId, contains(a.hash));
    expect(a.hash, isNot(b.hash));
    // Custom (Hugging Face) voices use "<pack>#<n>"; no overlap either.
    expect(a.voiceId.contains('#'), isFalse);
  });

  test('the voice points at the stored sample and the cloning model', () async {
    final a = await store.create('A', clip());
    final v = store.voiceFor(a);
    expect(v.id, a.voiceId);
    expect(v.pack.id, pocketPack.id);
    expect(v.pack.model, VoiceModel.pocket);
    expect(v.referencePath, store.sampleFile(a.id).path);
    expect(File(v.referencePath!).existsSync(), isTrue);
    expect(v.lang, 'en');
  });

  test('a missing sample marks the profile damaged, never throws', () async {
    final a = await store.create('A', clip());
    await store.sampleFile(a.id).delete();
    final loaded = (await store.load()).single;
    expect(loaded.usable, isFalse);
    expect(loaded.damage, contains('missing'));
    expect(loaded.name, 'A'); // still nameable, so it can be deleted
    await store.delete(a.id);
    expect(await store.load(), isEmpty);
  });

  test('a changed or truncated sample is caught by its hash', () async {
    final a = await store.create('A', clip());
    final other = clip(seed: 5, level: 0.3);
    await store.sampleFile(a.id).writeAsBytes(
        encodeWav16(other.samples, other.sampleRate));
    expect((await store.load()).single.damage, contains('changed'));

    await store.sampleFile(a.id).writeAsBytes([1, 2, 3]);
    expect((await store.load()).single.usable, isFalse);

    // Right content at the wrong sample rate is not accepted either.
    await store.sampleFile(a.id).writeAsBytes(encodeWav16(clip().samples, 16000));
    expect((await store.load()).single.usable, isFalse);
  });

  test('corrupt or incomplete profile.json is listed as damaged', () async {
    final a = await store.create('A', clip());
    final json = File(p.join(store.root.path, a.id, 'profile.json'));
    await json.writeAsString('{not json');
    var l = (await store.load()).single;
    expect(l.usable, isFalse);
    expect(l.id, a.id);

    await json.writeAsString(jsonEncode({'id': a.id, 'name': ''}));
    l = (await store.load()).single;
    expect(l.usable, isFalse);

    await json.writeAsString(jsonEncode({'id': 'someone-else', 'name': 'X', 'hash': 'h'}));
    expect((await store.load()).single.usable, isFalse);
  });

  test('a folder without profile.json (crash while creating) is cleaned up',
      () async {
    final half = Directory(p.join(store.root.path, 'deadbeef'))
      ..createSync(recursive: true);
    File(p.join(half.path, 'sample.wav')).writeAsBytesSync([0]);
    File(p.join(store.root.path, 'stray.txt')).writeAsStringSync('hi');
    expect(await store.load(), isEmpty);
    expect(half.existsSync(), isFalse);
  });

  test('a failed save leaves nothing behind', () async {
    // The root path is a file, so the profile folder cannot be created.
    final blocked = CloneProfileStore(Directory(p.join(tmp.path, 'blocked')));
    File(blocked.root.path).writeAsStringSync('in the way');
    expect(() => blocked.create('A', clip()), throwsA(isA<CloneProfileError>()));
  });

  test('bytesUsed counts the stored clips', () async {
    expect(await store.bytesUsed(), 0);
    await store.create('A', clip());
    expect(await store.bytesUsed(), greaterThan(8 * 24000 * 2));
  });

  test('a voice with a missing sample file refuses to start with a clear error',
      () async {
    // A pack folder with the right file names (empty files are enough:
    // locate only finds them).
    final voices = Directory(p.join(tmp.path, 'voices'));
    final packDir = Directory(p.join(voices.path, pocketPack.id))
      ..createSync(recursive: true);
    for (final f in pocketPack.files) {
      File(p.join(packDir.path, f)).writeAsBytesSync([0]);
    }
    final a = await store.create('A', clip());
    final vs = VoiceStore.at(voices);
    final files = await vs.locate(store.voiceFor(a));
    expect(files.paths['reference'], store.sampleFile(a.id).path);
    expect(files.model, VoiceModel.pocket);

    await store.sampleFile(a.id).delete();
    expect(
        () => vs.locate(store.voiceFor(a)),
        throwsA(predicate(
            (e) => e is StateError && '$e'.contains('sample for A is missing'))));
  });
}
