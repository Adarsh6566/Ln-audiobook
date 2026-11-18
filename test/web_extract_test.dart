import 'dart:io';

import 'package:audiobook/web/heuristic.dart';
import 'package:audiobook/web/page_blocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

// A made-up chapter page with the usual clutter around the story.
const _novelPage = '''
<html><head><title>Chapter 12: The Bridge - Great Novel | NovelSite</title></head>
<body>
<header><div class="logo">NovelSite</div><a href="/">Home</a></header>
<div class="breadcrumbs"><a href="/">Home</a> › <a href="/n/great">Great Novel</a></div>
<div class="row">
  <div class="sidebar"><h3>Popular</h3><ul><li><a href="/a">Other Novel A</a></li>
  <li><a href="/b">Other Novel B</a></li></ul></div>
  <div class="main">
    <h1 class="chapter-title">Chapter 12: The Bridge</h1>
    <div class="nav"><a href="/n/great/11">Previous Chapter</a> <a href="/n/great">Index</a> <a href="/n/great/13">Next Chapter</a></div>
    <div class="chapter-content" id="chr-content">
      <p>The bridge had been standing for three hundred years, and tonight it would fall.</p>
      <p>Arin knew this the way he knew his own name, with the bone-deep certainty of a man who had already seen it happen twice.</p>
      <p>"You're sure?" Tess asked, though she was already reaching for her rope.</p>
      <p>He nodded. The wind tugged at his cloak as if trying to pull him back toward the city and the warm lights he had left behind.</p>
      <p>They began to run.</p>
    </div>
    <div class="nav"><a href="/n/great/11">Previous Chapter</a> <a href="/n/great/13">Next Chapter</a></div>
    <div class="comments"><h3>Comments (42)</h3><p><a href="/u/x">reader99</a>: first! thanks for the chapter</p></div>
  </div>
</div>
<footer><a href="/tos">Terms</a> <a href="/privacy">Privacy</a></footer>
</body></html>
''';

// Old-style site: text separated by <br> inside one div.
const _brPage = '''
<html><head><title>Ch 5 – Old Site</title></head><body>
<div id="menu"><a href="/">Home</a> | <a href="/list">List</a></div>
<div id="content">The morning came grey and cold over the valley.<br><br>
Lin opened the shutters and watched the mist lift from the fields, slow as an old man rising.<br><br>
Somewhere below, a dog barked twice and then fell silent again.</div>
<a href="/ch4">&lt; Prev</a> <a rel="next" href="/ch6">Next &gt;</a>
</body></html>
''';

void main() {
  test('finds the story among sidebar, nav, comments and footer', () {
    final page = PageBlocks.parse(_novelPage, Uri.parse('https://site.test/n/great/12'));
    final guess = guessContent(page)!;
    final story = page.blocks.sublist(guess.start, guess.end + 1);

    expect(story.first.text, startsWith('The bridge had been standing'));
    expect(story.last.text, 'They began to run.');
    expect(story.length, 5);
    expect(guessTitle(page, guess), 'Chapter 12: The Bridge');
    expect(findNextLink(page).toString(), 'https://site.test/n/great/13');
    expect(findPrevLink(page).toString(), 'https://site.test/n/great/11');
  });

  test('splits <br>-separated text into separate blocks', () {
    final page = PageBlocks.parse(_brPage, Uri.parse('https://old.test/ch5'));
    final guess = guessContent(page)!;
    final story = page.blocks.sublist(guess.start, guess.end + 1);

    expect(story.map((b) => b.text), [
      'The morning came grey and cold over the valley.',
      'Lin opened the shutters and watched the mist lift from the fields, slow as an old man rising.',
      'Somewhere below, a dog barked twice and then fell silent again.',
    ]);
    expect(findNextLink(page).toString(), 'https://old.test/ch6');
    expect(findPrevLink(page).toString(), 'https://old.test/ch4');
  });

  test('scripts, hidden elements and nav menus never become blocks', () {
    final page = PageBlocks.parse('''
      <body><script>var x = "do not read";</script>
      <nav>Menu Home About</nav><div style="display: none">hidden text</div>
      <p>Visible story text.</p></body>''', Uri.parse('https://x.test/'));
    expect(page.blocks.map((b) => b.text), ['Visible story text.']);
  });

  // Real pages saved locally (not committed); skipped when absent.
  final dir = Platform.environment['WEB_FIXTURES_DIR'];
  for (final name in ['royalroad', 'wuxiaworld']) {
    final file = dir == null ? null : File(p.join(dir, '$name.html'));
    test('real page: $name', () {
      final page = PageBlocks.parse(
          file!.readAsStringSync(), Uri.parse('https://$name.test/chapter'));
      final guess = guessContent(page)!;
      final story = page.blocks.sublist(guess.start, guess.end + 1);
      final chars = story.fold(0, (n, b) => n + b.text.length);
      // ignore: avoid_print
      print('$name: ${page.blocks.length} blocks, story ${guess.start}-${guess.end} '
          '(${story.length} blocks, $chars chars)\n'
          '  title: ${guessTitle(page, guess)}\n'
          '  first: ${_short(story.first.text)}\n'
          '  last:  ${_short(story.last.text)}\n'
          '  next:  ${findNextLink(page)}\n'
          '  prev:  ${findPrevLink(page)}');
      expect(chars, greaterThan(3000));
    }, skip: file == null || !file.existsSync() ? 'no fixture' : false);
  }
}

String _short(String s) => s.length <= 90 ? s : '${s.substring(0, 90)}…';
