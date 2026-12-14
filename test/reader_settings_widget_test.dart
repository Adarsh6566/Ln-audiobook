import 'dart:io';
import 'dart:typed_data';

import 'package:audiobook/reader/custom_fonts.dart';
import 'package:audiobook/services/settings.dart';
import 'package:audiobook/ui/widgets/font_manager_sheet.dart';
import 'package:audiobook/ui/widgets/text_settings_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'font_test_util.dart';

void main() {
  late Directory dir;
  late Settings settings;
  late CustomFontStore fonts;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('rs_widget');
  });
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> boot(WidgetTester t) async {
    await t.runAsync(() async {
      settings = await Settings.load(dir, secure: const FlutterSecureStorage());
      fonts = await CustomFontStore.open(
        Directory('${dir.path}/fonts'),
        register: (_, _) async {},
      );
    });
  }

  /// File writes finish on the real event loop, not the test clock.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 25; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump();
    }
  }

  Future<void> show(WidgetTester t, Widget sheet, {Size? size}) async {
    t.view.physicalSize = size ?? const Size(800, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: sheet)));
    await t.pump();
  }

  testWidgets('settings panel: groups, alignment, margins and theme', (
    t,
  ) async {
    await boot(t);
    await show(t, TextSettingsSheet(settings: settings, fonts: fonts));
    for (final group in [
      'FONT',
      'SIZE AND SPACING',
      'LAYOUT',
      'THEME',
      'HIGHLIGHT',
    ]) {
      expect(find.text(group), findsOneWidget);
    }
    expect(find.text('Default'), findsNothing); // font row shows the face name
    expect(find.text('Literata'), findsOneWidget);

    await t.tap(find.text('Justified'));
    await settle(t);
    expect(settings.textAlign, 'justify');

    await t.tap(find.text('Extra wide'));
    await settle(t);
    expect(settings.readerMargin, 3);

    await t.scrollUntilVisible(
      find.text('Sepia'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(find.text('Sepia'));
    await settle(t);
    expect(settings.readerBackground, 'sepia');
    // Typography is display-only: nothing here may touch the audio format.
    expect(settings.speed, 1.0);
  });

  testWidgets('reset to defaults restores typography only', (t) async {
    await boot(t);
    await t.runAsync(
      () => settings.update(
        textSize: 26,
        paragraphSpacing: 2.0,
        textAlign: 'justify',
        speed: 1.5,
      ),
    );
    await show(t, TextSettingsSheet(settings: settings, fonts: fonts));
    await t.scrollUntilVisible(
      find.text('Reset to defaults'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(find.text('Reset to defaults'));
    await settle(t);
    expect(settings.textSize, 18);
    expect(settings.paragraphSpacing, 1.0);
    expect(settings.textAlign, 'start');
    expect(settings.speed, 1.5);
  });

  testWidgets('font manager: add, select, rename, delete an imported font', (
    t,
  ) async {
    await boot(t);
    var picks = <({String name, Uint8List bytes})?>[
      (name: 'lora.ttf', bytes: fakeFont(family: 'Lora Test')),
    ];
    await show(
      t,
      FontManagerSheet(
        settings: settings,
        fonts: fonts,
        pickFile: () async => picks.removeAt(0),
      ),
    );
    expect(find.text('Default'), findsOneWidget);

    await t.tap(find.text('Add a font (.ttf or .otf)'));
    await settle(t);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Lora Test'), findsOneWidget);
    expect(settings.readerFont, startsWith(customFontPrefix));

    // Back to the default face, then to the imported one.
    await t.tap(find.text('Literata'));
    await settle(t);
    expect(settings.readerFont, 'literata');
    await t.tap(find.text('Lora Test'));
    await settle(t);
    expect(settings.readerFont, startsWith(customFontPrefix));

    // Rename.
    await t.tap(find.byTooltip('Font options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Rename'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'My Lora');
    await t.tap(find.text('Save'));
    await settle(t);
    await t.pumpAndSettle();
    expect(find.text('My Lora'), findsOneWidget);

    // Delete: the default face comes back.
    await t.tap(find.byTooltip('Font options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Delete').last);
    await settle(t);
    await settle(t);
    expect(find.text('My Lora'), findsNothing);
    expect(settings.readerFont, 'literata');
    expect(fonts.fonts, isEmpty);
  });

  testWidgets('a corrupt file shows a message and adds nothing', (t) async {
    await boot(t);
    await show(
      t,
      FontManagerSheet(
        settings: settings,
        fonts: fonts,
        pickFile: () async =>
            (name: 'x.ttf', bytes: Uint8List.fromList(List.filled(40, 7))),
      ),
    );
    await t.tap(find.text('Add a font (.ttf or .otf)'));
    await settle(t);
    await t.pump(const Duration(milliseconds: 100));
    expect(
      find.textContaining('not a TrueType or OpenType font'),
      findsOneWidget,
    );
    expect(fonts.fonts, isEmpty);
    expect(settings.readerFont, 'literata');
  });
}
