import 'dart:convert';
import 'dart:io';

import 'package:audiobook/reader/custom_fonts.dart';
import 'package:audiobook/services/settings.dart';
import 'package:audiobook/ui/reader_typography.dart';
import 'package:audiobook/ui/theme.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'font_test_util.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('typo_test'));
  tearDown(() => dir.delete(recursive: true));

  Future<Settings> open() =>
      Settings.load(dir, secure: const FlutterSecureStorage());
  Future<void> write(Map<String, Object?> json) =>
      File('${dir.path}/settings.json').writeAsString(jsonEncode(json));

  test('an old settings file gets the default typography', () async {
    await write({'readerFont': 'inter', 'textSize': 20, 'lineSpacing': 1.2});
    final s = await open();
    expect(s.readerFont, 'inter');
    expect(s.textSize, 20);
    expect(s.readerMargin, 1);
    expect(s.paragraphSpacing, 1.0);
    expect(s.textAlign, 'start');
  });

  test('wideMargins from an old file maps onto the new margin level', () async {
    await write({'wideMargins': true});
    expect((await open()).readerMargin, 2);
    await write({'wideMargins': false});
    expect((await open()).readerMargin, 1);
  });

  test('new keys persist, are clamped, and unknown values fall back', () async {
    final s = await open();
    await s.update(readerMargin: 3, paragraphSpacing: 9, textAlign: 'justify');
    expect(s.paragraphSpacing, 2.0);
    expect(s.wideMargins, isTrue); // old key stays meaningful
    var again = await open();
    expect(again.readerMargin, 3);
    expect(again.paragraphSpacing, 2.0);
    expect(again.textAlign, 'justify');

    await write({'textAlign': 'sideways', 'readerMargin': 99});
    again = await open();
    expect(again.textAlign, 'start');
    expect(again.readerMargin, 3);
  });

  test('the old wideMargins switch still works through update', () async {
    final s = await open();
    await s.update(wideMargins: true);
    expect(s.readerMargin, 2);
    await s.update(wideMargins: false);
    expect(s.readerMargin, 1);
  });

  test('a selected imported font survives a restart', () async {
    final s = await open();
    await s.update(readerFont: '${customFontPrefix}abc');
    expect((await open()).readerFont, 'custom:abc');
  });

  group('ReaderTypography', () {
    test('defaults use the built-in face and a left-aligned column', () async {
      final t = ReaderTypography.from(await open(), null);
      expect(t.family, readingFamily);
      expect(t.isCustom, isFalse);
      expect(t.align, TextAlign.start);
      expect(t.marginDp, 24);
      expect(t.gapAfter(1), 16);
      expect(t.gapAfter(0), 22);
    });

    test(
      'a deleted or unloaded custom font falls back to the default face',
      () async {
        final s = await open();
        await s.update(readerFont: 'custom:missing');
        final fonts = await CustomFontStore.open(
          Directory('${dir.path}/f'),
          register: (_, _) async {},
        );
        final t = ReaderTypography.from(s, fonts);
        expect(t.family, readingFamily);
        expect(t.isCustom, isFalse);
      },
    );

    test(
      'a loaded custom font is used, with glyph fallbacks available',
      () async {
        final fonts = await CustomFontStore.open(
          Directory('${dir.path}/f'),
          register: (_, _) async {},
        );
        final f = await fonts.import(fakeFont(), 'x.ttf');
        final s = await open();
        await s.update(readerFont: f.settingValue, paragraphSpacing: 2.0);
        final t = ReaderTypography.from(s, fonts);
        expect(t.family, f.family);
        expect(t.isCustom, isTrue);
        expect(t.gapAfter(3), 32);
        final style = reading(null, family: t.family);
        expect(
          style.fontFamilyFallback,
          containsAll([teluguSerifFamily, teluguSansFamily, readingFamily]),
        );
      },
    );

    test('the measure scales with size and margin level', () async {
      final s = await open();
      await s.update(textSize: 20, readerMargin: 0);
      final narrowest = ReaderTypography.from(s, null);
      await s.update(readerMargin: 3);
      final widest = ReaderTypography.from(s, null);
      expect(narrowest.maxWidth, greaterThan(widest.maxWidth));
      expect(widest.marginDp, greaterThan(narrowest.marginDp));
    });
  });
}
