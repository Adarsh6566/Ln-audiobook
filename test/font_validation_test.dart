import 'dart:typed_data';

import 'package:audiobook/reader/font_validation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'font_test_util.dart';

void main() {
  group('validateFontBytes accepts', () {
    test('a TrueType font and reads its family name', () {
      final info = validateFontBytes(fakeFont(family: 'Lora Test'));
      expect(info.format, 'ttf');
      expect(info.family, 'Lora Test');
    });

    test('an OpenType (CFF) font', () {
      final info = validateFontBytes(fakeFont(cff: true));
      expect(info.format, 'otf');
    });

    test('a font whose name table is missing (family is just null)', () {
      final info = validateFontBytes(fakeFont(drop: const ['name']));
      expect(info.family, isNull);
    });
  });

  group('validateFontBytes rejects without throwing anything else', () {
    void rejects(Uint8List bytes, [Object? message]) {
      expect(
        () => validateFontBytes(bytes),
        throwsA(
          isA<FontImportError>().having(
            (e) => e.message,
            'message',
            message ?? isNotEmpty,
          ),
        ),
      );
    }

    test('empty, tiny and random files', () {
      rejects(Uint8List(0), contains('empty'));
      rejects(Uint8List.fromList([1, 2, 3]), contains('not a font'));
      rejects(
        Uint8List.fromList(List.generate(500, (i) => (i * 37) & 0xFF)),
        contains('TrueType or OpenType'),
      );
    });

    test('a text file renamed to .ttf', () {
      rejects(Uint8List.fromList('Hello, I am not a font at all.'.codeUnits));
    });

    test('over the size cap', () {
      rejects(Uint8List(maxFontBytes + 1), contains('too large'));
    });

    test('web fonts and collections get a clear message', () {
      rejects(
        Uint8List.fromList([0x77, 0x4F, 0x46, 0x46, 0, 0, 0, 0, 0, 0, 0, 0]),
        contains('woff'),
      );
      rejects(
        Uint8List.fromList([0x74, 0x74, 0x63, 0x66, 0, 0, 0, 0, 0, 0, 0, 0]),
        contains('collections'),
      );
    });

    test('truncated at every length never crashes', () {
      final good = fakeFont();
      for (var cut = 0; cut < good.length; cut++) {
        try {
          validateFontBytes(Uint8List.sublistView(good, 0, cut));
        } on FontImportError {
          // expected
        }
      }
    });

    test('missing required tables', () {
      rejects(fakeFont(drop: const ['glyf']), contains('incomplete'));
      rejects(fakeFont(drop: const ['cmap']), contains('incomplete'));
      rejects(
        fakeFont(cff: true, drop: const ['CFF ']),
        contains('incomplete'),
      );
    });

    test('a bad head table', () {
      rejects(fakeFont(headMagic: 0x12345678), contains('damaged'));
    });

    test('a table that points past the end of the file', () {
      final bytes = fakeFont();
      // Corrupt the first record's length.
      ByteData.sublistView(bytes).setUint32(12 + 12, 0x7FFFFFFF);
      rejects(bytes, contains('damaged'));
    });

    test('a table count the file cannot hold', () {
      final bytes = fakeFont();
      ByteData.sublistView(bytes).setUint16(4, 150);
      rejects(bytes, contains('damaged'));
    });
  });

  test('fontNameFromFile tidies a file name', () {
    expect(fontNameFromFile('My-Font_Bold.ttf'), 'My Font Bold');
    expect(fontNameFromFile('___.otf'), 'Imported font');
  });
}
