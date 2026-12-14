// Section 10.5 tests for customization packs (lib/packs).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:audiobook/packs/contrast.dart';
import 'package:audiobook/packs/limits.dart';
import 'package:audiobook/packs/pack_archive.dart';
import 'package:audiobook/packs/pack_effects.dart';
import 'package:audiobook/packs/pack_error.dart';
import 'package:audiobook/packs/pack_parser.dart';
import 'package:audiobook/packs/pack_registry.dart';
import 'package:audiobook/packs/schemas.dart';
import 'package:audiobook/packs/svg_sanitizer.dart';
import 'package:flutter_test/flutter_test.dart';

const appVersion = '0.5.0';

Uint8List _b(String s) => Uint8List.fromList(utf8.encode(s));

/// Builds a pack's file map with a correct manifest hash.
Map<String, Uint8List> buildFiles({
  String id = 'test-pack',
  String type = 'skip_rules',
  Object? data,
  Map<String, Uint8List> extra = const {},
  Map<String, Object?> manifestOverrides = const {},
  bool fixHash = true,
  String version = '1.0.0',
}) {
  final files = <String, Uint8List>{
    'data.json': _b(jsonEncode(data ?? {'phrases': ['Translated by Foo']})),
    ...extra,
  };
  final manifest = <String, Object?>{
    'id': id,
    'name': 'Test pack',
    'type': type,
    'version': version,
    'schema_version': 1,
    'author': 'Tester',
    'description': 'A pack for tests.',
    'licence': 'CC0-1.0',
    'min_app_version': '0.1.0',
    'sha256': payloadSha256(files),
    'files': files.keys.toList()..sort(),
    ...manifestOverrides,
  };
  files['manifest.json'] = _b(jsonEncode(manifest));
  return files;
}

PackException? _fails(void Function() f) {
  try {
    f();
  } on PackException catch (e) {
    return e;
  }
  return null;
}

Uint8List zipOf(Map<String, Uint8List> files) {
  final a = Archive();
  files.forEach((k, v) => a.addFile(ArchiveFile(k, v.length, v)));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

Map<String, Object?> theme(Map<String, String> colors) =>
    {'mode': 'dark', 'colors': colors};

void main() {
  group('schema (10.5 #1)', () {
    test('a valid pack of each type parses', () {
      final cases = <String, Object>{
        'theme': theme({'background': '#101010', 'onBackground': '#F0F0F0'}),
        'text_preset': {'fontSize': 20, 'lineSpacing': 1.4, 'margins': 16},
        'skip_rules': {'phrases': ['Please support the author']},
        'pronunciation': {
          'entries': [
            {'word': 'Hermione', 'say': 'her my oh nee'}
          ]
        },
        'voice_preset': {'voiceId': 'piper-amy', 'speed': 1.2, 'pauseScale': 1.0},
        'shelf_preset': {'sort': 'title', 'layout': 'list'},
      };
      cases.forEach((type, data) {
        final p = parsePack(buildFiles(type: type, data: data), appVersion: appVersion);
        expect(p.type.wire, type);
      });
    });

    test('unknown keys are rejected at every level', () {
      // manifest
      var e = _fails(() => parsePack(
          buildFiles(manifestOverrides: {'run': 'evil.sh'}),
          appVersion: appVersion));
      expect(e?.reason, PackFailure.unknownKey);
      // payload
      e = _fails(() => parsePack(
          buildFiles(data: {'phrases': ['a'], 'regex': '.*'}),
          appVersion: appVersion));
      expect(e?.reason, PackFailure.unknownKey);
      // theme cannot touch the error red or amber position colours
      e = _fails(() => parsePack(
          buildFiles(
              type: 'theme',
              data: theme({
                'background': '#000000',
                'onBackground': '#FFFFFF',
                'error': '#00FF00'
              })),
          appVersion: appVersion));
      expect(e?.reason, PackFailure.unknownKey);
      // nested entry
      e = _fails(() => parsePack(
          buildFiles(type: 'pronunciation', data: {
            'entries': [
              {'word': 'a', 'say': 'b', 'pattern': 'x+'}
            ]
          }),
          appVersion: appVersion));
      expect(e?.reason, PackFailure.unknownKey);
    });

    test('limits: phrase length, entry count, bad types, schema version', () {
      expect(
          _fails(() => parsePack(
              buildFiles(data: {'phrases': ['x' * (maxPhraseLength + 1)]}),
              appVersion: appVersion))?.reason,
          PackFailure.badValue);
      expect(
          _fails(() => parsePack(
              buildFiles(data: {
                'phrases': List.generate(maxPhraseEntries + 1, (i) => 'p$i')
              }),
              appVersion: appVersion))?.reason,
          PackFailure.badValue);
      expect(
          _fails(() => parsePack(buildFiles(type: 'plugin'), appVersion: appVersion))
              ?.reason,
          PackFailure.badValue);
      expect(
          _fails(() => parsePack(
              buildFiles(manifestOverrides: {'schema_version': 2}),
              appVersion: appVersion))?.reason,
          PackFailure.unsupported);
      expect(
          _fails(() => parsePack(
              buildFiles(manifestOverrides: {'min_app_version': '9.0.0'}),
              appVersion: appVersion))?.reason,
          PackFailure.unsupported);
    });

    test('oversize packs and files are rejected', () {
      final big = Uint8List(maxPackBytes + 1);
      expect(_fails(() => readPackZip(big))?.reason, PackFailure.tooLarge);

      // Highly compressible content: small zip, huge declared size.
      final bomb = zipOf({
        'data.json': _b('{"phrases":["a"]}'),
        'pad.json': Uint8List(maxPackBytes + 10),
      });
      expect(bomb.length, lessThan(maxPackBytes));
      expect(_fails(() => readPackZip(bomb))?.reason, PackFailure.tooLarge);

      expect(
          _fails(() => checkFileSize('a.svg', maxSvgBytes + 1))?.reason,
          PackFailure.tooLarge);
      expect(
          _fails(() => checkFileSize('a.ttf', maxFontBytes + 1))?.reason,
          PackFailure.tooLarge);
      expect(
          _fails(() => checkTotals(List.filled(maxPackFiles + 1, 1)))?.reason,
          PackFailure.tooManyFiles);
    });

    test('file types: only json, svg, png, ttf, otf', () {
      expect(_fails(() => checkPackPath('run.exe'))?.reason, PackFailure.badFileType);
      expect(_fails(() => checkPackPath('code.js'))?.reason, PackFailure.badFileType);
      expect(_fails(() => checkPackPath('a/b.svg')), isNull);
      // A font in a theme is refused.
      final files = buildFiles(
          type: 'theme',
          data: theme({'background': '#000000', 'onBackground': '#FFFFFF'}),
          extra: {'f.ttf': Uint8List(10)});
      expect(_fails(() => parsePack(files, appVersion: appVersion))?.reason,
          PackFailure.badFileType);
    });

    test('a bundled font needs a licence', () {
      final noLicence = buildFiles(
          type: 'text_preset',
          data: {'fontFamily': 'Foo', 'fontFile': 'foo.ttf'},
          extra: {'foo.ttf': Uint8List(10)});
      expect(_fails(() => parsePack(noLicence, appVersion: appVersion))?.reason,
          PackFailure.missingKey);
      final ok = buildFiles(
          type: 'text_preset',
          data: {'fontFamily': 'Foo', 'fontFile': 'foo.ttf', 'fontLicence': 'OFL-1.1'},
          extra: {'foo.ttf': Uint8List(10)});
      expect(_fails(() => parsePack(ok, appVersion: appVersion)), isNull);
    });
  });

  group('SVG sanitiser (10.5 #2)', () {
    test('strips script, foreignObject, image, external hrefs, events', () {
      const dirty = '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10" onload="x()">
  <script>alert(1)</script>
  <foreignObject><div>hi</div></foreignObject>
  <image href="http://evil.example/a.png"/>
  <a href="http://evil.example"><rect width="1" height="1"/></a>
  <rect width="5" height="5" onclick="x()" fill="url(http://evil.example/x.svg#a)" style="fill:url(#g)"/>
  <circle cx="1" cy="1" r="1" fill="url(#g)"/>
  <linearGradient id="g" xlink:href="http://evil.example/g"><stop offset="0" stop-color="#fff"/></linearGradient>
  <path d="M0 0L5 5" stroke="red"/>
</svg>''';
      final out = sanitizeSvg(dirty).svg;
      for (final bad in [
        'script', 'foreignObject', '<image', 'evil.example', 'onclick', 'onload',
        '<a ', 'alert', 'style='
      ]) {
        expect(out, isNot(contains(bad)), reason: bad);
      }
      expect(out, contains('<rect'));
      expect(out, contains('<circle'));
      expect(out, contains('url(#g)')); // local gradient reference is fine
      expect(out, contains('<path'));
    });

    test('rejects DOCTYPE, wrong root, malformed, oversize', () {
      expect(
          _fails(() => sanitizeSvg(
              '<!DOCTYPE svg [<!ENTITY a "b">]><svg xmlns="http://www.w3.org/2000/svg"/>'))
              ?.reason,
          PackFailure.unsafeSvg);
      expect(_fails(() => sanitizeSvg('<html/>'))?.reason, PackFailure.unsafeSvg);
      expect(_fails(() => sanitizeSvg('<svg'))?.reason, PackFailure.unsafeSvg);
      expect(_fails(() => sanitizeSvg('<svg>${' ' * maxSvgBytes}</svg>'))?.reason,
          PackFailure.tooLarge);
    });

    test('a cover-set pack stores only the sanitised SVG', () {
      final svg = _b(
          '<svg xmlns="http://www.w3.org/2000/svg"><script>x</script><rect width="1" height="1"/></svg>');
      final files = buildFiles(
          type: 'cover_set',
          data: {
            'covers': [
              {'id': 'c1', 'name': 'One', 'svg': 'c1.svg', 'palette': ['#112233']}
            ]
          },
          extra: {'c1.svg': svg});
      final p = parsePack(files, appVersion: appVersion).payload as CoverSetPayload;
      expect(p.covers.single.svg, isNot(contains('script')));
      expect(p.covers.single.svg, contains('<rect'));
    });
  });

  group('archive (10.5 #3)', () {
    test('path traversal, absolute and odd names are rejected', () {
      for (final bad in [
        '../evil.json',
        'a/../../evil.json',
        '/etc/passwd.json',
        'C:/x.json',
        'a\\b.json',
        'caf\u00e9.json',
        'a//b.json',
        '.hidden.json',
        './a.json',
      ]) {
        expect(_fails(() => checkPackPath(bad))?.reason, PackFailure.unsafePath,
            reason: bad);
      }
    });

    test('a zip containing a traversal entry is rejected before use', () {
      final zip = zipOf({
        '../../outside.json': _b('{}'),
        'data.json': _b('{}'),
      });
      expect(_fails(() => readPackZip(zip))?.reason, PackFailure.unsafePath);
    });

    test('install never writes outside the pack folder', () async {
      final dir = await Directory.systemTemp.createTemp('packs_trav');
      addTearDown(() => dir.delete(recursive: true));
      final reg = await PackRegistry.load(Directory('${dir.path}/app'),
          appVersion: appVersion);
      final zip = zipOf({'../escaped.json': _b('{}')});
      await expectLater(reg.install(zip), throwsA(isA<PackException>()));
      expect(File('${dir.path}/escaped.json').existsSync(), isFalse);
      expect(File('${dir.path}/app/escaped.json').existsSync(), isFalse);
    });
  });

  group('integrity (10.5 #4)', () {
    test('hash mismatch is rejected', () {
      final files = buildFiles();
      files['data.json'] = _b('{"phrases":["tampered"]}');
      expect(_fails(() => parsePack(files, appVersion: appVersion))?.reason,
          PackFailure.hashMismatch);
    });

    test('file list must match the manifest', () {
      final files = buildFiles();
      files['extra.json'] = _b('{}');
      expect(_fails(() => parsePack(files, appVersion: appVersion))?.reason,
          PackFailure.badManifest);
    });

    test('a pack edited on disk after install is skipped on next load', () async {
      final dir = await Directory.systemTemp.createTemp('packs_disk');
      addTearDown(() => dir.delete(recursive: true));
      final root = Directory('${dir.path}/app');
      var reg = await PackRegistry.load(root, appVersion: appVersion);
      await reg.install(zipOf(buildFiles()));
      await reg.setEnabled('test-pack', true);
      File('${root.path}/packs/test-pack/1.0.0/data.json')
          .writeAsStringSync('{"phrases":["injected"]}');
      reg = await PackRegistry.load(root, appVersion: appVersion);
      expect(reg.mutedPhrases, isEmpty);
      expect(reg.skipped.single.reason, contains('checksum'));
    });
  });

  group('theme contrast (10.5 #5)', () {
    test('low-contrast pairs are clamped to AA', () {
      final p = parsePack(
          buildFiles(
              type: 'theme',
              data: theme({
                'background': '#808080',
                'onBackground': '#8A8A8A',
                'readerBackground': '#FFFFFF',
                'readerText': '#EEEEEE',
              })),
          appVersion: appVersion).payload as ThemePayload;
      expect(p.adjustments, isNotEmpty);
      for (final (fg, bg) in [
        ('onBackground', 'background'),
        ('readerText', 'readerBackground')
      ]) {
        final ratio = contrastRatio(
            Rgb.parse(p.colors[fg], fg), Rgb.parse(p.colors[bg], bg));
        expect(ratio, greaterThanOrEqualTo(4.5), reason: fg);
      }
      // Backgrounds are never touched.
      expect(p.colors['background'], '#808080');
    });

    test('good themes are untouched; alpha and shorthand colours are refused', () {
      final p = parsePack(
          buildFiles(
              type: 'theme',
              data: theme({'background': '#000000', 'onBackground': '#FFFFFF'})),
          appVersion: appVersion).payload as ThemePayload;
      expect(p.adjustments, isEmpty);
      for (final bad in ['#FFF', '#FFFFFF80', 'white', 'rgb(0,0,0)']) {
        expect(
            _fails(() => parsePack(
                buildFiles(
                    type: 'theme',
                    data: theme({'background': '#000000', 'onBackground': bad})),
                appVersion: appVersion))?.reason,
            PackFailure.badValue,
            reason: bad);
      }
    });

    test('clamp reaches AA on every mid-grey background', () {
      for (var v = 0; v <= 255; v += 5) {
        final bg = Rgb(v, v, v);
        final fixed = clampForContrast(bg, bg);
        expect(contrastRatio(fixed, bg), greaterThanOrEqualTo(4.5), reason: '$v');
      }
    });
  });

  group('skip rules only mute (10.5 #6)', () {
    test('muting leaves the display text byte-identical', () {
      const text = 'Chapter one. Translated by Foo, please support the author. The end.';
      final before = text;
      final spans = findMuteSpans(text, ['translated by foo', 'Please Support The Author']);
      expect(text, before);
      expect(spans.length, 2);
      for (final s in spans) {
        expect(s.start, inInclusiveRange(0, text.length));
        expect(s.end, inInclusiveRange(s.start, text.length));
      }
      expect(text.substring(spans.first.start, spans.first.end), 'Translated by Foo');
    });

    test('overlapping and adjacent matches merge; empty rules do nothing', () {
      final spans = findMuteSpans('aaaa', ['aa', 'aaa']);
      expect(spans.length, 1);
      expect(spans.single.start, 0);
      expect(spans.single.end, 4);
      expect(findMuteSpans('abc', ['zzz']), isEmpty);
    });

    test('a skip-rule pack cannot carry a delete or regex field', () {
      for (final key in ['delete', 'remove', 'regex', 'replace']) {
        expect(
            _fails(() => parsePack(
                buildFiles(data: {'phrases': ['a'], key: true}),
                appVersion: appVersion))?.reason,
            PackFailure.unknownKey,
            reason: key);
      }
    });
  });

  group('registry and cache identity', () {
    late Directory dir;
    late PackRegistry reg;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('packs_reg');
      reg = await PackRegistry.load(Directory('${dir.path}/app'),
          appVersion: appVersion);
    });
    tearDown(() => dir.delete(recursive: true));

    Uint8List pron(String id, {String say = 'her my oh nee', String version = '1.0.0'}) =>
        zipOf(buildFiles(
            id: id,
            type: 'pronunciation',
            version: version,
            data: {
              'entries': [
                {'word': 'Hermione', 'say': say}
              ]
            }));

    test('toggling a pronunciation pack changes the cache identity (10.5 #7)',
        () async {
      expect(reg.cacheIdentity(), '');
      await reg.install(pron('pron-one'));
      expect(reg.cacheIdentity(), '', reason: 'installed but not enabled');
      await reg.setEnabled('pron-one', true);
      final on = reg.cacheIdentity();
      expect(on, isNotEmpty);
      await reg.setEnabled('pron-one', false);
      expect(reg.cacheIdentity(), '');
      await reg.setEnabled('pron-one', true);
      expect(reg.cacheIdentity(), on, reason: 'stable for the same state');
      // New version or different content changes it too.
      await reg.install(pron('pron-one', say: 'her my oh ne', version: '1.1.0'));
      expect(reg.cacheIdentity(), isNot(on));
    });

    test('order of speech packs matters; non-speech packs do not', () async {
      await reg.install(pron('pron-one'));
      await reg.install(pron('pron-two', say: 'other'));
      await reg.setEnabled('pron-one', true);
      await reg.setEnabled('pron-two', true);
      final ab = reg.cacheIdentity();
      await reg.move('pron-two', 0);
      expect(reg.cacheIdentity(), isNot(ab));

      await reg.install(zipOf(buildFiles(
          id: 'shelf-one',
          type: 'shelf_preset',
          data: {'sort': 'title'})));
      final before = reg.cacheIdentity();
      await reg.setEnabled('shelf-one', true);
      expect(reg.cacheIdentity(), before);
    });

    test('earlier pronunciation pack wins on conflict', () async {
      await reg.install(pron('pron-one'));
      await reg.install(pron('pron-two', say: 'other'));
      await reg.setEnabled('pron-one', true);
      await reg.setEnabled('pron-two', true);
      expect(reg.pronunciations['hermione'], 'her my oh nee');
    });

    test('invalid pack is refused and defaults stay (10.5 #8)', () async {
      final bad = buildFiles(data: {'phrases': ['a'], 'regex': 'x'});
      await expectLater(reg.install(zipOf(bad)), throwsA(isA<PackException>()));
      expect(reg.entries, isEmpty);
      expect(reg.mutedPhrases, isEmpty);
      expect(reg.activeTheme, isNull);
      expect(reg.cacheIdentity(), '');
    });

    test('a pack that breaks after install is skipped with a reason', () async {
      await reg.install(zipOf(buildFiles()));
      await reg.setEnabled('test-pack', true);
      Directory('${dir.path}/app/packs/test-pack').deleteSync(recursive: true);
      final again = await PackRegistry.load(Directory('${dir.path}/app'),
          appVersion: appVersion);
      expect(again.skipped.single.id, 'test-pack');
      expect(again.skipped.single.reason, isNotEmpty);
      expect(again.mutedPhrases, isEmpty);
    });

    test('a corrupt packs.json falls back to defaults', () async {
      File('${dir.path}/app/packs.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{not json');
      final again = await PackRegistry.load(Directory('${dir.path}/app'),
          appVersion: appVersion);
      expect(again.entries, isEmpty);
      expect(again.safeMode, isFalse);
      expect(again.skipped, isNotEmpty);
    });

    test('safe mode disables every pack and survives restart', () async {
      await reg.install(zipOf(buildFiles()));
      await reg.install(zipOf(buildFiles(
          id: 'dark-theme',
          type: 'theme',
          data: theme({'background': '#000000', 'onBackground': '#FFFFFF'}))));
      await reg.setEnabled('test-pack', true);
      await reg.setEnabled('dark-theme', true);
      expect(reg.mutedPhrases, isNotEmpty);
      expect(reg.activeTheme, isNotNull);
      expect(reg.cacheIdentity(), isNotEmpty);

      await reg.setSafeMode(true);
      expect(reg.mutedPhrases, isEmpty);
      expect(reg.activeTheme, isNull);
      expect(reg.pronunciations, isEmpty);
      expect(reg.cacheIdentity(), '');

      final again = await PackRegistry.load(Directory('${dir.path}/app'),
          appVersion: appVersion);
      expect(again.safeMode, isTrue);
      expect(again.activeTheme, isNull);
      await again.setSafeMode(false);
      expect(again.activeTheme, isNotNull);
    });

    test('only one theme is active; uninstall reverts', () async {
      Uint8List t(String id, String bg) => zipOf(buildFiles(
          id: id,
          type: 'theme',
          data: theme({'background': bg, 'onBackground': '#FFFFFF'})));
      await reg.install(t('theme-a', '#000000'));
      await reg.install(t('theme-b', '#111111'));
      await reg.setEnabled('theme-a', true);
      await reg.setEnabled('theme-b', true);
      expect(reg.entries.where((e) => e.enabled).map((e) => e.id), ['theme-b']);
      expect(reg.activeTheme!.colors['background'], '#111111');
      await reg.remove('theme-b');
      expect(reg.activeTheme, isNull);
      expect(Directory('${dir.path}/app/packs/theme-b').existsSync(), isFalse);
    });

    test('registry file is written atomically (no .tmp left)', () async {
      await reg.install(zipOf(buildFiles()));
      expect(File('${dir.path}/app/packs.json').existsSync(), isTrue);
      expect(File('${dir.path}/app/packs.json.tmp').existsSync(), isFalse);
      final j = jsonDecode(File('${dir.path}/app/packs.json').readAsStringSync());
      expect(j['safe_mode'], false);
      expect(j['packs'].single['enabled'], false);
    });
  });
}
