// Guard tests for CleanDoc (the Lumen requirements' "ten guard tests").
import 'dart:io';

import 'package:audiobook/text/clean_doc.dart';
import 'package:flutter_test/flutter_test.dart';

String fx(String n) => File('test/fixtures/$n').readAsStringSync();

void main() {
  group('CleanDoc', () {
    test('broken_v1: watermark gone from plain, no tags, story kept', () {
      final d = cleanPayload(fx('broken_v1.html'), rootSelector: '#content');
      expect(d.plain, isNot(contains('novelhub')));
      expect(d.plain, isNot(contains('OFFICIAL-novels')));
      expect(d.plain, isNot(contains('Unlock')));
      expect(d.plain, isNot(contains('<')));
      expect(d.plain, contains('official story of the mill'));
      expect(d.plain, contains('lit a lamp'));
      expect(d.removed, isNotEmpty);
      // Audit log keeps hashes and lengths, never the text.
      expect(d.removed.every((r) => r.hash.length == 16), isTrue);
    });

    test('hidden watermark is absent from every spoken paragraph', () {
      final d = cleanPayload(fx('broken_v1.html'));
      for (final s in d.spokenParagraphs) {
        expect(s.toLowerCase(), isNot(contains('novelhub')));
        expect(s, isNot(contains('OFFICIAL-novels')));
      }
    });

    test('idempotent; plain text with a literal < survives', () {
      final d = cleanPayload(fx('broken_v1.html'));
      expect(cleanPlain(d.plain).plain, d.plain);
      const prose = 'If x < y then stop.\nNext line.';
      expect(cleanPayload(prose).plain, prose);
    });

    test('nested divs flatten to blocks', () {
      final d = cleanPayload(fx('nested_divs.html'));
      expect(d.plain, 'One.\nTwo and three.');
      expect(d.blocks.length, 2);
    });

    test('entities decode exactly once', () {
      final single = cleanPayload(fx('entities.html'));
      expect(single.plain, 'Tom & Jerry said "hi" <b>not a tag</b>');
      // Double-encoded HTML (no real tags): decoded once into real markup.
      final dbl = cleanPayload('&lt;p&gt;Hello &amp;amp; bye&lt;/p&gt;');
      expect(dbl.plain, 'Hello & bye');
    });

    test('zero-width: Latin junk removed, Telugu ZWJ/ZWNJ preserved', () {
      expect(cleanPayload(fx('zero_width_latin.html')).plain, 'Hello world again');
      const telugu = 'క్‌ష క్‍ష';
      expect(cleanPayload(telugu).plain, telugu);
      expect(stripZeroWidth('a‌b'), 'ab');
      expect(stripZeroWidth('క‍'), 'క‍');
    });

    test('boilerplate needs two signals', () {
      final removed = <RemovedItem>[];
      expect(cleanParagraphs(['It was the official version of events.'], removed),
          ['It was the official version of events.']);
      expect(removed, isEmpty);
      expect(
          cleanParagraphs(['He left. Read the latest chapters at foo.com now.'], removed),
          ['He left.']);
      expect(removed.length, 1);
    });

    test('lone link is muted, not deleted; author note is folded', () {
      final d = cleanPayload('<p>Story line.</p><p>See novelhub.com</p>'
          '<p>A/N: thanks for reading!</p>');
      expect(d.plain, contains('novelhub.com'));
      expect(d.spokenParagraphs, ['Story line.']);
      expect(d.muteSpans.length, 2);
    });

    test('style rules, comments, aria-hidden handled; root ancestors kept', () {
      final d = cleanPayload('<div aria-hidden="true"><p>Spoken.</p></div>'
          '<p aria-hidden="true">Gone.</p><!-- c --><p>Kept.</p>',
          rootSelector: 'p');
      expect(d.plain, contains('Spoken.'));
      expect(d.plain, isNot(contains('Gone.')));
    });

    test('JSON-wrapped html is unwrapped', () {
      final d = cleanPayload('{"data":{"content":"<p>Hi there.</p>","id":1}}');
      expect(d.plain, 'Hi there.');
    });
  });

  group('TextAnchor', () {
    test('offsets stay inside plain; re-anchors after a version change', () {
      const old = 'Intro line. The wheel began to turn at midnight. End.';
      final a = TextAnchor(old.indexOf('The wheel'), 'The wheel began to turn', 0);
      const newer = 'The wheel began to turn at midnight. End.';
      expect(a.resolve(newer), 0);
      expect(TextAnchor(9999, '', 0).resolve(newer), lessThanOrEqualTo(newer.length));
      expect(TextAnchor.at(newer, 9999).resolve(newer), newer.length);
    });
  });
}
