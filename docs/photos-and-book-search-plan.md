# Plan: Photos to audio, and Find a book

Two new ways to get a book onto the shelf. Feature 1 is built. Feature 2 is built (see "Feature 2: status" at the end).

---

## Feature 1: Photos of pages to audio (built)

**What the user does:** Add → *Photos of pages* → take photos with the camera
(as many as needed) or choose existing photos from the gallery → drag to
reorder, remove bad shots → *Read text* → check/fix the text → *Save*. The
result is a normal book in the library (origin label "Photos") with a chapter
list, read aloud by the same voices as PDFs and EPUBs.

### How it works

| Step | Where | Notes |
|---|---|---|
| Capture / pick | `ui/photo_import_screen.dart` (`image_picker`) | Photos scaled to 2400 px long side, JPEG 88. Camera only where the platform has one (Android); Windows gets "Choose photos". Photos lost when Android kills the app during capture are recovered (`retrieveLostData`). |
| Read text (OCR) | `books/page_reader.dart` | Two engines, picked on the screen. **On this phone**: Google ML Kit, offline, free, Latin script only, Android only. **Claude AI**: `claude-opus-5-5` reads the photo; works in any language (Telugu included) and on Windows; needs the API key from Settings; costs about 2–3 US cents a page. |
| Rebuild paragraphs | `books/ocr_text.dart` | ML Kit returns lines with boxes. A new paragraph starts at a bigger gap, an indent, or a sentence-ending short line. Hyphenated line breaks are joined ("thir-" + "teen"). Page numbers and running headers are dropped (reuses `cleanNoise`). A sentence cut off at the bottom of a page continues onto the next page. |
| Review | `_ReviewScreen` | The whole text is editable before saving. A blank line means a new paragraph. |
| Chapters | `books/photo_book.dart` | Text is cut at "Chapter N" / "అధ్యాయం N" headings (reuses `splitIntoChapters`); no headings makes one chapter. |
| Save | `Library.addImported` / new `Library.appendImported` | New book, **or add the pages to an existing photo book**, so a printed book can be scanned over several sittings. |

### Later improvements (not built)

- **Telugu offline:** ML Kit has no Telugu model. Options: Tesseract
  (`tel.traineddata`, ~10 MB download like a voice pack), or keep Claude for
  Telugu. Tesseract quality on phone photos is noticeably worse.
- **Page cleanup before OCR:** auto-crop the page, straighten it, flatten
  curl (the ML Kit Document Scanner API on Android gives this nearly free and
  also replaces the camera screen; worth trying).
- **Two-page spreads:** detect a photo of two facing pages and split it down
  the middle.
- **Windows offline OCR:** `Windows.Media.Ocr` through a small platform
  channel.
- **Batch AI reading:** for 100+ pages, run several pages at once (3–4 in
  parallel) to cut the wait.

---

## Feature 2: Find a book by name (plan only)

**What the user does:** Add → *Find a book* → type a title ("Pride and
Prejudice", "Lord of the Mysteries") → see results grouped by kind →
tap one → either **Download** (a whole book file, added like an imported
EPUB) or **Read online** (added as a web novel, fetched chapter by chapter).

### What we already have

Most of the "read online chapter by chapter" half is already in the app:

- `WebChapterSource` already follows each chapter's **next** link to
  find the next chapter, and caches text on disk.
- `ChapterExtractor` + `site_recipes` + `AiChapterFinder` already pull the
  story text out of a chapter page and find its next/previous links.
- `BrowserFetcher` already gets pages that block plain downloads.
- `importBook` already turns an EPUB/PDF into a book.

So Feature 2 is mostly a **search and discovery layer** in front of these,
plus "download all chapters now".

### Sources, and a rule on what we search

Only sources that give the book away legally: public-domain libraries,
authors' own free postings, and Creative Commons sites. Sites that rehost
pirated books or scraped translations are left out. That keeps the app safe
to share, and these sources also have stable APIs and clean files.

**Tier A: downloadable books (best result, try first)**

| Source | How we search | What we get |
|---|---|---|
| Project Gutenberg | Gutendex JSON API (`gutendex.com/books?search=`) | EPUB (70k+ public-domain books) |
| Standard Ebooks | OPDS catalog | Carefully edited EPUBs |
| Internet Archive / Open Library | `archive.org/advancedsearch.php`, only items that can be downloaded freely (not lending-only) | EPUB/PDF |
| Wikisource | MediaWiki API, export as EPUB | Public-domain texts in many languages, **Telugu included** |

**Tier B: read-online web novels (for books that have no file)**

| Source | How we search |
|---|---|
| Royal Road, Scribble Hub, Wattpad, AO3, other sites where authors post their own work | A **search adapter** per site: search-page URL template + how to read the result list + how to find "Chapter 1" from the novel's index page. Stored like `site_recipes`, so new sites can be added without an app update. |
| Anything else | **Claude web search** (if the API key is set): "find where *title* can be read free online, chapter 1 link". Each link Claude returns is **checked by us**: fetch it, run `ChapterExtractor`, and accept it only if story text **and** a working *next* link come out. Sites the user adds by hand also work. |

### Flow and pieces to build

1. `search/book_search.dart`: a `BookSource` interface
   (`Future<List<SearchHit>> search(String query)`), one class per source,
   run in parallel with a timeout; results merged, duplicates removed by
   normalised title + author.
2. `SearchHit`: title, author, cover URL, language, source, and either a
   `downloadUrl` (Tier A) or a `firstChapterUrl` / `indexUrl` (Tier B).
3. `ui/find_book_screen.dart`: search box; results in two sections,
   *Download* and *Read online*, with source and language badges.
4. **Download path:** stream the file to temp with a progress bar → hand it
   to `importBook` (EPUB preferred over PDF, since PDF chapters are guessed).
5. **Read-online path:** index page → find Chapter 1 (site adapter, or
   the first link in the chapter list, or Claude as a fallback) → existing
   `Library.addFromChapter`. From there the current next-link logic takes
   over.
6. **Download all chapters** (new, for read-online books): a background
   job that walks next links ahead of the listener, saving each chapter.
   Polite crawling: one request at a time, 1–2 s apart, stop on errors or
   repeats, resume after restarts, progress shown on the book tile. That
   makes web novels listenable offline, like a downloaded book.
7. **Next-link quality checks** (the weak spot): detect loops (next points to
   a page already seen), "next" links that go to an ad or index page
   (no story text extracted → stop and ask), and paywalled chapters.

### Order of work

1. Gutenberg + Standard Ebooks + Wikisource search → download → import
   (small, clean APIs, quick win).
2. Find-book screen with both result sections.
3. Royal Road / Scribble Hub adapters + index → Chapter 1.
4. Download-all-chapters background job.
5. Claude web-search fallback with verification.
6. Internet Archive (messier metadata, many lending-only items to filter out).

### Open questions for later

- Which languages matter most for search? Telugu public-domain texts are
  mostly on Wikisource.
- Should "download all chapters" be on by default, or chosen per book?
- Allow users to add their own search sites (URL template), or keep a fixed
  list?


---

## Feature 2: status (built, version 0.5.0)

**How it works:** Add → *Find a book* → type a novel's name.

1. **lightnovel.to first.** The site's search is asked; a result counts as the
   book only if every word of the name is in its title. Tapping it reads the
   first chapter, puts the novel on the shelf and starts the audiobook;
   later chapters are fetched as you listen by following each page's "next"
   link (the existing web-novel reader).
2. **Not there (or the site is down)?** The search goes on by itself to free
   libraries (Standard Ebooks, Project Gutenberg, Wikisource, Telugu
   Wikisource for Telugu names). Tapping a result downloads the EPUB and
   imports it like a file you picked: chapter list, then listen.
3. A button *Look for a free download instead* is shown when the novel *is*
   on lightnovel.to but you would rather have a file.
4. **Still nothing?** *Search the web with AI* (needs the API key) asks Claude
   for places to read it free; those open in *Add link*, which shows what
   will be read before saving.

**Checked live (Nov 2026), in the real app on Windows:** "mother of learning"
is found on lightnovel.to, tapping it starts the audiobook (chapters 1-4
load through the existing chapter loader); "pride and prejudice" reroutes to
Standard Ebooks and imports as 65 chapters; Telugu "వేమన" reroutes to
Telugu Wikisource. `integration_test/find_book_smoke_test.dart` repeats the
first two in the app.

**Not checked:** a real phone; the AI web search (needs an API key); reading
photos with ML Kit (Android only) or Claude (needs a key).

**Not covered / ideas:** justlightnovel.com is a parked domain and
empirenovel.com sits behind a Cloudflare bot check, so neither has an
adapter (more sites can be added once their search and chapter layouts are
known). Saving a whole web novel for offline listening is not built.
