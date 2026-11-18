import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audiobook/audio/loudness.dart';
import 'package:audiobook/text/numbers.dart';
import 'package:audiobook/text/sentences.dart';
import 'package:flutter_test/flutter_test.dart';

double _db(double x) => 20 * math.log(x) / math.ln10;

void main() {
  group('numbers are spelled out for the voice', () {
    test('amounts, money, percentages, decimals, ordinals and times', () {
      expect(spellOutNumbers('He paid 2,000 pounds for the house.'),
          'He paid two thousand pounds for the house.');
      expect(spellOutNumbers('The bounty was 1,234,567 pounds.'),
          'The bounty was one million two hundred and thirty four thousand '
          'five hundred and sixty seven pounds.');
      expect(spellOutNumbers('He had £2,000 and \$1 and €5.50.'),
          'He had two thousand pounds and one dollar and five euros fifty.');
      expect(spellOutNumbers('There were 15 soli and 3 pence.'),
          'There were fifteen soli and three pence.');
      expect(spellOutNumbers('About 3.5 meters, 21st in line, 50% of them.'),
          'About three point five meters, twenty first in line, fifty percent of them.');
      expect(spellOutNumbers('At 10:30, 7:05 and 9:00.'),
          'At ten thirty, seven oh five and nine o\'clock.');
      expect(spellOutNumbers('Between 5-10 men, agent 007.'),
          'Between five to ten men, agent zero zero seven.');
    });

    test('plain four-digit numbers are years; with a comma, amounts', () {
      expect(spellOutNumbers('The year 1349 of the Fifth Epoch.'),
          'The year thirteen forty nine of the Fifth Epoch.');
      expect(spellOutNumbers('In 1905, 1900, 2005 and 2024.'),
          'In nineteen oh five, nineteen hundred, two thousand and five and twenty twenty four.');
      expect(spellOutNumbers('Exactly 1,349 coins.'),
          'Exactly one thousand three hundred and forty nine coins.');
    });

    test('word forms', () {
      expect(numberWords(0), 'zero');
      expect(numberWords(1005), 'one thousand and five');
      expect(numberWords(110), 'one hundred and ten');
      expect(ordinalWords(12), 'twelfth');
      expect(ordinalWords(40), 'fortieth');
      expect(ordinalWords(103), 'one hundred and third');
    });

    test('chapter headings and the reader pipeline', () {
      expect(joinForSpeech(['Chapter 512: The Hidden Sage']),
          'Chapter five hundred and twelve: The Hidden Sage');
      expect(joinForSpeech(['Mr. Fool paid No. 5 a sum of £2,000.']),
          'Mister Fool paid number five a sum of two thousand pounds.');
    });
  });

  group('speech is brought to a hearing level', () {
    // A 220 Hz "voice" at [amplitude], with a pause in the middle.
    Float32List voice(double amplitude, {int rate = 22050}) => Float32List.fromList([
          for (var i = 0; i < rate; i++)
            i > rate * 0.4 && i < rate * 0.6 ? 0.0 : amplitude * math.sin(2 * math.pi * 220 * i / rate),
        ]);
    double rmsDb(Float32List x) {
      final speech = [for (final v in x) if (v != 0) v];
      return _db(math.sqrt(speech.fold(0.0, (s, v) => s + v * v) / speech.length));
    }

    double peak(Float32List x) => x.fold(0.0, (m, v) => math.max(m, v.abs()));

    test('a quiet voice is made louder, up to the target level', () {
      final quiet = voice(0.08); // about -25 dB, like most voices
      final out = normalizeLoudness(quiet, 22050);
      expect(rmsDb(quiet), lessThan(-24));
      expect(rmsDb(out), closeTo(speechLevelDb, 1.5));
    });

    test('peaks never exceed the ceiling, even with a lot of gain', () {
      // Spiky speech: quiet with short loud bursts.
      final x = voice(0.05);
      for (var i = 0; i < x.length; i += 2000) {
        x[i] = 0.9;
      }
      final out = normalizeLoudness(x, 22050);
      expect(peak(out), lessThanOrEqualTo(0.89 + 1e-6));
    });

    test('silence stays silent; pauses do not count as quiet speech', () {
      expect(normalizeLoudness(Float32List(1000), 22050), everyElement(0.0));
      final out = normalizeLoudness(voice(0.2), 22050);
      expect(out[(22050 * 0.5).round()], 0.0);
    });
  });
}
