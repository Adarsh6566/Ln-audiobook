import 'dart:convert';
import 'dart:io';

import 'package:audiobook/services/settings.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Screen-off playback preference: defaults match how the app always behaved,
/// choices survive a restart, and an older settings.json loads untouched.
void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('settings_bg'));
  tearDown(() => dir.delete(recursive: true));

  Future<Settings> open() => Settings.load(dir, secure: const FlutterSecureStorage());

  test('an old settings file keeps background playback on and prompt open',
      () async {
    await File('${dir.path}/settings.json')
        .writeAsString(jsonEncode({'speed': 1.25, 'voiceId': 'alan'}));
    final s = await open();
    expect(s.backgroundPlayback, isTrue);
    expect(s.backgroundPromptDismissed, isFalse);
    expect(s.speed, 1.25);
  });

  test('choices persist across a restart', () async {
    final s = await open();
    await s.update(backgroundPlayback: false, backgroundPromptDismissed: true);
    final again = await open();
    expect(again.backgroundPlayback, isFalse);
    expect(again.backgroundPromptDismissed, isTrue);
  });
}
