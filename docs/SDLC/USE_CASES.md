# Use cases

Actor: **Reader**, the single person using the app on their phone or PC. There is no other actor: no accounts, no backend.

| ID | Use case | Outcome | Current state (see PRODUCTION_BASELINE.md) |
|---|---|---|---|
| UC-01 | Discover content | Find a book by title or source | Built (Find a book: lightnovel.to, Standard Ebooks, Gutenberg, Wikisource, optional AI search). No cover/description/history. |
| UC-02 | Import content | Add a book from a URL, EPUB, PDF or photos | Built. No TXT, no scanned PDF, no multi-file import, no file duplicate check. |
| UC-03 | Manage library | View, organise, remove, retrieve books | Built: search, filter, sort, favourites, rename, trash with 30-day restore. |
| UC-04 | Listen to books | Turn text into speech and listen | Built: on-device TTS, voices, cache, background play. No whole-novel download. |
| UC-05 | Control playback | Voice, speed, pauses, navigation | Speed, voice, sentence and chapter skip built. No time-based skip, queue, or adjustable pauses. |
| UC-06 | Resume reading | Continue at the exact place | Built (per-book position plus a bookmark per chapter). No manual bookmarks. |
| UC-07 | Manage offline data | Voices, cache, storage | Partial: download/remove voices, clear generated audio. No storage usage view. |
| UC-08 | Personalise | Reader look and playback defaults | Partial: text size, theme mode, default voice/speed. No font family or spacing. |
| UC-09 | Monitor activity | History and statistics | Playback log only on main. Statistics exist as uncommitted work. |
| UC-10 | Maintain app | Settings, diagnostics, recovery | Partial: settings, playback log, secure key storage. No backup or restore. |
