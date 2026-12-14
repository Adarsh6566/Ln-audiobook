import 'dart:typed_data';

import 'package:audiobook/tts/clone_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
