import 'package:audiobook/bench/voice_benchmark.dart';
import 'package:audiobook/text/sentences.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('splitSentences', () {
    test('splits on end punctuation', () {
      expect(splitSentences('It rained. She left! Why?'),
          ['It rained.', 'She left!', 'Why?']);
    });

    test('keeps closing quotes with their sentence', () {
      expect(splitSentences('"You\'re late," he said. "I was followed." She sat.'),
          ['"You\'re late," he said.', '"I was followed."', 'She sat.']);
    });

    test('does not split after titles or initials', () {
      expect(splitSentences('Dr. Harlan met J. K. Smith. Then he left.'),
          ['Dr. Harlan met J. K. Smith.', 'Then he left.']);
    });

    test('"No." is an abbreviation only before a number', () {
      expect(splitSentences('She opened No. 17 quietly. He said no. Then silence.'),
          ['She opened No. 17 quietly.', 'He said no.', 'Then silence.']);
    });

    test('ellipsis before lowercase continues the sentence', () {
      expect(splitSentences('Well... maybe not. Fine.'),
          ['Well... maybe not.', 'Fine.']);
    });

    test('very long sentences are cut at a clause boundary', () {
      final long = '${'word ' * 50}first half; ${'more ' * 30}end.';
      final parts = splitSentences(long);
      expect(parts.length, greaterThan(1));
      expect(parts.first.endsWith(';'), isTrue);
      expect(parts.every((s) => s.length <= 300), isTrue);
    });
  });

  group('short sentences are never spoken alone', () {
    List<String> spoken(String text, {bool titleFirst = false}) => [
          for (final u in speechUnits(splitIntoParagraphs(text), titleFirst: titleFirst))
            u.text,
        ];

    test('an interjection joins the sentence after it, with a comma', () {
      expect(spoken('Boom! The door exploded inward.'),
          ['Boom, The door exploded inward.']);
      expect(spoken('Bang! Bang! Two shots rang out.'),
          ['Bang, Bang, Two shots rang out.']);
      expect(spoken('"Ahh!" Klein screamed, clutching his head.'),
          ['"Ahh," Klein screamed, clutching his head.']);
    });

    test('inside a sentence too ("Ahh!" he said)', () {
      expect(joinForSpeech(['"Nooooo!" she cried.']), '"Nooooo," she cried.');
      expect(joinForSpeech(['Well... maybe not.']), 'Well, maybe not.');
      expect(joinForSpeech(['Dr. Harlan met J. K. Smith.']), 'Doctor Harlan met J K Smith.');
    });

    test('at the end of a paragraph it joins the sentence before', () {
      expect(spoken('He did not move at all. Boom!'),
          ['He did not move at all, Boom.']);
    });

    test('a paragraph of only short lines joins the next paragraph', () {
      expect(spoken('It was quiet.\nBoom!\nPa! Pa!\nThe wall came down.'),
          ['It was quiet.', 'Boom, Pa, Pa, The wall came down.']);
    });

    test('at the end of a chapter it joins the paragraph before', () {
      expect(spoken('The wall came down.\nBoom!'), ['The wall came down, Boom.']);
    });

    test('ordinary sentences are left alone', () {
      expect(spoken('Klein was silent. He did not answer the question.'),
          ['Klein was silent.', 'He did not answer the question.']);
    });

    test('abbreviations are spelled out, so no period splits a name', () {
      expect(joinForSpeech(['Mr. Fool nodded slowly.']), 'Mister Fool nodded slowly.');
      expect(
          spellOutAbbreviations(
              'Mr. Fool, Mrs. Sharron and Dr. Aaron met at St. George Street.'),
          'Mister Fool, Missus Sharron and Doctor Aaron met at Saint George Street.');
      expect(spellOutAbbreviations('Baker St. was quiet, etc. and so on.'),
          'Baker Street was quiet, et cetera and so on.');
      expect(spellOutAbbreviations('He opened No. 17 and Vol. 2, e.g. the red one.'),
          'He opened number 17 and volume 2, for example the red one.');
      expect(spellOutAbbreviations('Written by J. K. Rowling.'), 'Written by J K Rowling.');
      // At a sentence end the period stays; "no." is only a word here.
      expect(spellOutAbbreviations('He looked at Mr. Fool. He said no. Then the Dr.'),
          'He looked at Mister Fool. He said no. Then the Dr.');
      // A short sentence with a title still joins its neighbour.
      expect(spoken('Mr. Fool. He bowed and said nothing at all.'),
          ['Mister Fool, He bowed and said nothing at all.']);
    });

    test('a chapter title stands alone, even a short one', () {
      expect(spoken('Prologue\nPa! The whip cracked.', titleFirst: true),
          ['Prologue', 'Pa, The whip cracked.']);
      expect(spoken('Prologue\nPa!', titleFirst: true), ['Prologue', 'Pa!']);
    });

    test('a short line before a scene break joins the one before it', () {
      final units = speechUnits(
          splitIntoParagraphs('The house burned.\nBoom!\n* * *\nMorning came slowly.'));
      expect(units.map((u) => u.text),
          ['The house burned, Boom.', 'Morning came slowly.']);
      expect(units.first.sentences, [(0, 0), (1, 0)]);
    });
  });

  group('splitIntoParagraphs', () {
    test('detects scene breaks and drops blank lines', () {
      final paragraphs = splitIntoParagraphs('One. Two.\n\n* * *\n***\nThree.');
      expect(paragraphs.map((p) => p.isSceneBreak), [false, true, true, false]);
      expect(paragraphs.first.sentences, ['One.', 'Two.']);
    });

    test('expands "Ch. 3"', () {
      expect(splitIntoParagraphs('See Ch. 3 for more.').single.sentences,
          ['See Chapter 3 for more.']);
    });

    test('sample passage splits sensibly', () {
      final paragraphs = splitIntoParagraphs(samplePassage);
      expect(paragraphs.where((p) => p.isSceneBreak).length, 1);
      final sentences = paragraphs.expand((p) => p.sentences).toList();
      expect(sentences, contains('Dr. Harlan finally raised his eyes.'));
      expect(sentences,
          contains('Mira pulled her hood lower and pushed open the door of No. 17.'));
    });
  });
}
