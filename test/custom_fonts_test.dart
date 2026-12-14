import 'dart:io';
import 'dart:typed_data';

import 'package:audiobook/reader/custom_fonts.dart';
import 'package:audiobook/reader/font_validation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'font_test_util.dart';

void main() {
  late Directory dir;
  late List<String> registered;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fonts_test');
    registered = [];
  });
  tearDown(() => dir.delete(recursive: true));

  Future<CustomFontStore> open({bool failRegister = false}) =>
      CustomFontStore.open(
        dir,
        register: (family, bytes) async {
          if (failRegister) throw StateError('engine said no');
          registered.add(family);
        },
      );

  test(
    'import copies the file, registers a unique family and persists',
    () async {
      final store = await open();
      final a = await store.import(fakeFont(family: 'Alpha'), 'a.ttf');
      final b = await store.import(fakeFont(family: 'Alpha'), 'a-copy.ttf');
      expect(a.name, 'Alpha');
      expect(a.family, isNot(b.family)); // same font twice never collides
      expect(registered, [a.family, b.family]);
      expect(File('${dir.path}/${a.file}').existsSync(), isTrue);

      final again = await open();
      expect(again.fonts.map((f) => f.id), [a.id, b.id]);
      expect(again.byId(a.id)!.name, 'Alpha');
    },
  );

  test('a font without a readable name uses the file name', () async {
    final store = await open();
    final f = await store.import(
      fakeFont(drop: const ['name']),
      'Fancy_Script-Italic.otf',
    );
    expect(f.name, 'Fancy Script Italic');
  });

  test('corrupt files are rejected and leave nothing behind', () async {
    final store = await open();
    await expectLater(
      store.import(
        Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]),
        'bad.ttf',
      ),
      throwsA(isA<FontImportError>()),
    );
    expect(store.fonts, isEmpty);
    expect(dir.listSync().where((e) => !e.path.endsWith('.json')), isEmpty);
  });

  test('a font the engine refuses is removed again', () async {
    final store = await open(failRegister: true);
    await expectLater(
      store.import(fakeFont(), 'x.ttf'),
      throwsA(isA<FontImportError>()),
    );
    expect(store.fonts, isEmpty);
    expect(dir.listSync(), isEmpty);
  });

  test('rename and delete', () async {
    final store = await open();
    final f = await store.import(fakeFont(), 'x.ttf');
    await store.rename(f.id, '  My serif  ');
    expect((await open()).byId(f.id)!.name, 'My serif');
    await store.rename(f.id, '   '); // blank is ignored
    expect(store.byId(f.id)!.name, 'My serif');

    await store.delete(f.id);
    expect(store.fonts, isEmpty);
    expect(File('${dir.path}/${f.file}').existsSync(), isFalse);
    expect((await open()).fonts, isEmpty);
  });

  test(
    'familyForSetting: custom face when loaded, else null (default face)',
    () async {
      final store = await open();
      final f = await store.import(fakeFont(), 'x.ttf');
      expect(store.familyForSetting(f.settingValue), f.family);
      expect(store.familyForSetting('literata'), isNull);
      expect(store.familyForSetting('${customFontPrefix}gone'), isNull);
      await store.delete(f.id);
      expect(store.familyForSetting(f.settingValue), isNull);
    },
  );

  test(
    'after a restart a font loads lazily, and a failure marks it broken',
    () async {
      final first = await open();
      final f = await first.import(fakeFont(), 'x.ttf');
      registered.clear();

      final store = await open();
      expect(store.familyForSetting(f.settingValue), isNull); // not loaded yet
      await store.ensureLoaded(f.id);
      expect(registered, [f.family]);
      expect(store.familyForSetting(f.settingValue), f.family);
      await store.ensureLoaded(f.id); // idempotent
      expect(registered, hasLength(1));

      final failing = await open(failRegister: true);
      await failing.ensureLoaded(f.id);
      expect(failing.isBroken(f.id), isTrue);
      expect(failing.familyForSetting(f.settingValue), isNull);
    },
  );

  test(
    'entries whose file vanished, and a damaged index, are tolerated',
    () async {
      final store = await open();
      final f = await store.import(fakeFont(), 'x.ttf');
      File('${dir.path}/${f.file}').deleteSync();
      expect((await open()).fonts, isEmpty);

      File('${dir.path}/index.json').writeAsStringSync('{ not json');
      expect((await open()).fonts, isEmpty);
      File('${dir.path}/index.json').writeAsStringSync('[1, 2]');
      expect((await open()).fonts, isEmpty);
    },
  );
}
