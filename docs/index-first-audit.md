# Index-first opening: audit and decisions

Scope: every content type (online novel, EPUB, PDF; photo books share the PDF/EPUB path) opens on a chapter index first and never starts narration by itself. This note records what the code did at 0.7.0+16 ("Before"), then what changed ("After"). Phone-only behaviour is marked *awaiting device verification*.

## Before (0.7.0+16)

### Where each entry point went

| Entry point | EPUB / PDF | Online novel |
|---|---|---|
| Shelf tap (`library_screen.dart` `_openBook`) | `BookIndexScreen` (index) | **`openReader` → `reader.open(book)` → plays immediately**; no index screen at all (unless the book was a split page) |
| Shelf "Resume" button on the continue card (`openReader`) | same call: `reader.open` → **plays** | same, **plays** |
| New file import (`importFile`) | `BookIndexScreen` | n/a |
| Find a book, downloadable EPUB (`_download`) | `BookIndexScreen` | n/a |
| Find a book, read online (`_readOnline`) | n/a | fetched and extracted the **first chapter's text**, shelved it, `reader.open(book)` → **plays**, `pushReplacement(ReaderScreen)` |
| Add link, one chapter (`_listen`) | n/a | `reader.open(book)` → **plays**, `ReaderScreen` |
| Add link, page with several parts | n/a | `BookIndexScreen` |
| Share intent (Chrome → `ShareIntents` → `openAddLink`) | n/a | opens Add link, which fetches and *previews* automatically; no audio until the user taps Listen, then as "Add link" above |
| Photo import | `BookIndexScreen` | n/a |
| Mini player | pushes `ReaderScreen` directly; does not touch playback (kept) | same |

### Calls that start narration
- `ReaderController.open(book)` (default `autoplay: true`): shelf (web), Resume card, Find a book (online), Add link.
- `ReaderController.listenTo(book, i)`: `BookIndexScreen._listen` (chapter tap *and* the Resume button) and the reader's chapter sheet. It always plays: `open`/`jumpTo` hard-code autoplay, and for the chapter already loaded it calls `togglePlay()`.
- `openAddLink`, the share intent, `importFile` and the mini player start nothing.

### What `BookIndexScreen` did
Header (cover, title, kind chip, counts), a Resume button ("Continue: <chapter>"), the shared lazy `ChapterIndexList` (fixed row height, search, go-to, previous/next, current marker), a refresh button for web books. Tapping a row or Resume called `listenTo` → audio started, then `ReaderScreen` was pushed. It had no loading or error state for index discovery and was only reachable for web books through split pages.

### How the web chapter index (0.6.0) was reached
`TocDiscoverer` ran only as a side effect of reading: `WebChapterSource._discoverInBackground` after the first chapter loaded (stamps `Book.tocCheckedAt`), or `refreshIndex` past the end of the book. Results were merged by `Library.applyToc` (only appends after the last known chapter, so positions, bookmarks, cached text and audio stay valid). The only user-visible handle was the refresh button on `BookIndexScreen`, which a web novel never reached. The reader's chapter sheet (`ReaderChapterList`, same `ChapterIndexList`) showed the list once discovered.

### What the importers store
- **EPUB** (`books/epub.dart`): EPUB 3 `nav` (toc), else EPUB 2 NCX, else the spine (one chapter per spine document, label = first heading or "Section N"). Fewer than two TOC entries counts as no TOC. Entries are in order, entries pointing at an unknown file, empty labels, and an immediate repeat of the same file+fragment are dropped, and entries that go backwards are dropped. A repeat that is not adjacent (A, B, A#same-target) was **not** dropped. Titles are the book's real TOC labels.
- **PDF** (`books/pdf_book.dart`): chapter marks from PDF bookmarks, the printed contents page (page offset worked out), or "Chapter …" headings, whichever is richest (`chooseChapters`). Fewer than two marks → fixed blocks of 10 pages titled "Pages 1–10" (a page label, not an invented title). Text before the first mark becomes "Front matter" (a generic label). Titles are therefore real text from the file, or page ranges. The book stores only `ChapterRef(url book://id/i, title, skippable)`: **page numbers were not stored**.
- Both save all chapter text on import (`Library.addImported`), so opening an EPUB/PDF chapter never needs the network.

## Decisions
1. One screen for all kinds: `BookIndexScreen` (+ `ChapterIndexList`). Shelf, Find a book, Add link, import and share all end there.
2. Entering the reader happens only on picking a chapter or tapping Resume. Narration starts **only** on an explicit play:
   - `ReaderController.open`/`listenTo`/`jumpTo` keep `autoplay` defaulting to true (existing callers and tests unchanged); every opening path above now passes `autoplay: false`. The reader loads the chapter and prepares the first sentences, but the player stays paused; the Play button starts it.
   - Intentional behaviour kept: tapping the chapter that is **already playing** just opens the reader and leaves it playing; the mini player pushes the reader without touching playback; inside the reader, choosing a chapter from its sheet while audio is playing keeps playing at the new chapter (the listener asked for continuous audio), and stays paused if it was paused.
   - The shelf's continue-card "Resume" now opens the reader at the saved position, paused, like the index's Resume (previously it auto-played). This is a deliberate behaviour change to meet "never starts narration by itself".
3. Online novel: choosing a novel adds the book *without fetching chapter text* (`Library.addWebBook`), the index screen discovers the chapter list with a loading state, an error/Retry state and an honest "no chapter list found" note (offering to open the chapter that was pasted, which keeps the next-link behaviour). Chapter text is fetched when a chapter is opened. The index is cached in the book (`chapters`, `tocUrl`, `tocCheckedAt`) so reopening shows it instantly; the refresh button re-reads it.
4. EPUB: de-duplicate by (file, fragment) across the whole list, not only neighbours. PDF: store the start page on each chapter (optional `ChapterRef.page`, absent in old shelves) and show "p. N" in the list; page-range fallback titles are left as they are and do not repeat the page. No titles are invented and text extraction is untouched.
5. Reader reachability: the reader already has the chapter sheet (same list). It now marks read chapters for every kind, not only web.
6. `Library.audioFormat` is **not** bumped: no speech text, splitting, pauses or loudness changed.

## Verification
Unit and widget tests cover each item (see `test/index_first_test.dart`, `test/epub_test.dart`, `test/pdf_test.dart`, `test/library_compat_test.dart`). Live-site discovery, share intent from Chrome, background playback and everything else on a phone: *awaiting device verification*.
