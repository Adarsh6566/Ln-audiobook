import 'dart:io';

import 'package:audiobook/web/chapter_extractor.dart';
import 'package:audiobook/web/site_recipes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// A page built the way React/Next.js streams it: the chapter arrives inside
/// `<div hidden id="S:3">` and a script moves it into view. This is how
/// lightnovel.to serves its chapters; before the fix the app deleted the
/// hidden container and read the site menu instead of the story.
String _streamedPage(int n) => '''
<html><head><title>Chapter $n Slave Caravan - Shadow Slave - LightNovel</title></head>
<body>
<header><div class="menu"><a href="/">Home</a><a href="/lists">Reading lists</a>
<a href="/novels">All novels</a><a href="/genres">Genres</a></div></header>
<div hidden=""><p>Route announcer text that is really hidden and must stay out.</p></div>
<template id="B:0"><p>Loading placeholder that must stay out.</p></template>
<div hidden id="S:3">
<article class="py-9"><section data-chapter="chapter-$n">
<header><a href="/novel/shadow-slave">Shadow Slave</a><h1>Chapter $n Slave Caravan</h1>
<p>1,500 words</p></header>
<div id="chapter-content">
<p>Sunny dreamt of a mountain, jagged and lonesome, that dwarfed the other peaks of the chain and cut the night sky with its sharp edges.</p>
<p>It was a long march through the ash and the dust, and the slaves walked in silence beneath the pale light of a dying moon.</p>
<p>Nobody spoke of the Nightmare that waited for them at the end of the road, though every one of them thought of it constantly.</p>
<p>When the caravan finally stopped, Sunny sat down on a flat stone and watched the guards share out the last of the water.</p>
</div></section></article></div>
<footer><a href="/dmca">DMCA</a><a href="/terms">Terms</a><p>LightNovel indexes and links freely-available web fiction.</p></footer>
<a href="/novel/shadow-slave/chapter-${n + 1}" rel="next">Next chapter</a>
<script>/* swaps S:3 into place */</script>
</body></html>''';

void main() {
  late Directory tmp;
  late ChapterExtractor extractor;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('streamed');
    extractor = ChapterExtractor(
        await RecipeStore.open(File(p.join(tmp.path, 'r.json'))), null);
  });
  tearDown(() => tmp.delete(recursive: true));

  test('reads the chapter from a streamed (hidden) container, not the menu',
      () async {
    final parts = await extractor.extractChapters(
        _streamedPage(2), Uri.parse('https://lightnovel.to/novel/shadow-slave/chapter-2'));
    expect(parts.length, 1);
    final text = parts.single.paragraphs.join('\n');
    expect(text, contains('Sunny dreamt of a mountain'));
    expect(text, contains('watched the guards share out'));
    // Not the site's furniture, nor genuinely hidden or placeholder content.
    expect(text, isNot(contains('Reading lists')));
    expect(text, isNot(contains('DMCA')));
    expect(text, isNot(contains('Route announcer')));
    expect(text, isNot(contains('Loading placeholder')));
    expect(parts.single.title, 'Chapter 2 Slave Caravan');
    expect(parts.single.next.toString(),
        'https://lightnovel.to/novel/shadow-slave/chapter-3');
  });

  test('a page without streamed containers still drops its hidden elements', () async {
    const html = '''
<html><head><title>Chapter 1 - Novel | Site</title></head><body>
<div id="story">
<p>Sunny dreamt of a mountain, jagged and lonesome, that dwarfed the other peaks of the chain and cut the night sky.</p>
<p>It was a long march through the ash and the dust, and the slaves walked in silence beneath the pale light of a moon.</p>
<p>Nobody spoke of the Nightmare that waited for them at the end of the road, though every one of them thought of it.</p>
</div>
<div hidden id="popup"><p>Subscribe to our newsletter for a chance to win, enter your email address now please.</p></div>
</body></html>''';
    final parts = await extractor.extractChapters(
        html, Uri.parse('https://example.com/n/1'));
    expect(parts.single.paragraphs.join(' '), isNot(contains('newsletter')));
  });
}
