import 'dart:typed_data';

import 'package:audiobook/tts/clone_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  guardRetryTests();
  test('closeSentence adds a full stop only where the sentence is open', () {
    expect(closeSentence('Hello world'), 'Hello world.');
    expect(closeSentence('Hello world.'), 'Hello world.');
    expect(closeSentence('Really?'), 'Really?');
    expect(closeSentence('Stop!'), 'Stop!');
    expect(closeSentence('Wait…'), 'Wait…');
    expect(closeSentence('Chapter 3  '), 'Chapter 3.');
  });

  test('closing quotes and brackets are looked through', () {
    expect(closeSentence('"Go."'), '"Go."');
    expect(closeSentence('"Go"'), '"Go."');
    expect(closeSentence('He said (quietly)'), 'He said (quietly.)');
    expect(closeSentence('“No.”'), '“No.”');
  });

  test('a trailing comma or dash is replaced', () {
    expect(closeSentence('and then,'), 'and then.');
    expect(closeSentence('wait —'), 'wait .');
    expect(closeSentence('a;'), 'a.');
  });

  test('empty and quote-only text is left alone', () {
    expect(closeSentence(''), '');
    expect(closeSentence('   '), '');
    expect(closeSentence('"'), '"');
  });

  test('capRunaway cuts only audio that is absurdly long for the text', () {
    const rate = 24000;
    // "Hello world." allows 2 + 12 * 0.2 = 4.4 s.
    final ok = Float32List(rate * 2)..fillRange(0, rate * 2, 0.5);
    expect(identical(capRunaway(ok, rate, 'Hello world.'), ok), isTrue);

    final runaway = Float32List((rate * 37.7).round())..fillRange(0, rate * 37, 0.5);
    final cut = capRunaway(runaway, rate, 'Hello world.');
    expect(cut.length, (4.4 * rate).round());
    expect(cut.last, 0); // faded out, no click
    expect(cut[(2 * rate)], 0.5); // untouched before the fade
  });

  test('plausible length grows with the text', () {
    expect(maxPlausibleSeconds('x' * 100), greaterThan(maxPlausibleSeconds('x')));
    // A 170-character sentence took 9.1 s on the measured run.
    expect(maxPlausibleSeconds('x' * 170), greaterThan(9.1 * 2));
  });
}

// ── Runaway / silent output handling (measured 2026-12-15) ──────────────
void guardRetryTests() {
  Float32List tone(double seconds, {double amp = 0.3, int rate = 24000}) =>
      Float32List.fromList([
        for (var i = 0; i < (seconds * rate).round(); i++)
          amp * (i % 100 < 50 ? 1 : -1)
      ]);

  test('the native frame cap is generous for real speech, tight for a runaway', () {
    // Real speech measured 0.05 to 0.067 s a character, 1 s for "Oh God.".
    for (final (text, realSeconds) in [
      ('No.', 0.6),
      ('Oh, God.', 1.0),
      ('The rain had not stopped for three days.', 2.6),
      ('x' * 300, 18.0),
    ]) {
      expect(frameCap(text) * pocketSecondsPerFrame, greaterThan(realSeconds * 1.4),
          reason: text);
    }
    // ...and a 38 s runaway on a short line is stopped within seconds.
    expect(frameCap('No.') * pocketSecondsPerFrame, lessThan(3));
  });

  test('an output that reached the cap is a runaway; a normal one is ok', () {
    const text = 'The rain had not stopped for three days.';
    final cap = frameCapSeconds(text);
    expect(judgeCloneOutput(tone(2.6), 24000, text), CloneVerdict.ok);
    expect(judgeCloneOutput(tone(cap), 24000, text), CloneVerdict.runaway);
    expect(judgeCloneOutput(tone(38.4), 24000, 'No.'), CloneVerdict.runaway);
  });

  test('silence and empty output are judged silent', () {
    expect(judgeCloneOutput(Float32List(0), 24000, 'Hi.'), CloneVerdict.silent);
    expect(judgeCloneOutput(tone(1, amp: 0.001), 24000, 'Hi.'), CloneVerdict.silent);
  });

  test('chapter audio is stamped so a changed sample or setting regenerates', () {
    // Presets: unchanged from before this fix.
    expect(audioKey('alan', 22050), 'alan:22050');
    // Clones: the id carries the sample hash, the key the revision.
    final a = audioKey('clone-aaaaaaaa-111111111111', 24000);
    final b = audioKey('clone-aaaaaaaa-222222222222', 24000);
    expect(a, isNot(b));
    expect(a, endsWith(':c$cloneAudioRevision'));
    expect(audioKey('clone-aaaaaaaa-111111111111', 22050), isNot(a));
  });
}
