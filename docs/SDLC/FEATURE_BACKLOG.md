# Feature backlog

Status legend (checked against the code on 2026-12-14, branch `main` at `3c0fea0` plus uncommitted work):
- **Shipped**: in `main`, in the 0.5.0 baseline.
- **Uncommitted**: written in the working tree, tests pass, never committed or released.
- **Partial**: some of it exists.
- **Not built**.

"Task" is the single agent assignment that would deliver it. A requirement already Shipped needs only a verification task, not a build task.

## P0: core quality
| ID | Requirement | Status | Evidence / gap | Task |
|---|---|---|---|---|
| FR-001 | Delete a book safely | **Shipped** | Move to trash, 30-day restore, purge (`Library.restore`, `purgeExpiredTrash`, `trash_screen.dart`) | Verify only (A0) |
| FR-002 | Search library by title | **Shipped** | Title search in `library_screen.dart` | Verify only |
| FR-003 | Sort library | **Shipped** (recent, title, progress) + **Uncommitted** (date added) | `filter_sort_sheet.dart` | Commit "date added" (B) |
| FR-004 | Book progress indicator | **Shipped** | `_bookProgress` in library screen | Verify only |
| FR-005 | Chapter navigation | **Shipped** | Chapter drawer/sheet in reader, `BookIndexScreen`, "Bookmarked · n% heard" | Verify only |
| FR-006 | Sleep timer incl. stop after chapter | **Uncommitted** | Presets, custom, after-chapter, countdown; 2 controller tests. Not device-tested | Review and release (C) |
| FR-007 | Interruption recovery | **Partial** | Audio-focus handling and logging in `JustAudioOut`; recovery never verified on a device | Device verification then fixes (D) |
| FR-008 | Storage management | **Partial** | Voice delete exists in picker; "Clear generated audio" in Voice Lab; no sizes or usage view | E |

## P1: everyday usability
| ID | Requirement | Status | Evidence / gap | Task |
|---|---|---|---|---|
| FR-009 | Favourites + filter | **Shipped** | `Book.favourite`, filter chip | Verify only |
| FR-010 | Per-book voice and speed | **Uncommitted** | `Book.voiceId/speed`, `AppServices.setSpeed`, "Voice for this book" | Review and release (F) |
| FR-011 | TXT import | **Not built** | `importer.dart` handles EPUB/PDF only | G |
| FR-012 | 15-second rewind/forward | **Not built** | Only sentence and chapter skip. Needs a design: audio is per-sentence files, so "15 s" means skipping sentences by duration | H |
| FR-013 | Manual bookmarks | **Not built** | Existing marks are automatic, one per chapter; must not be replaced | I |
| FR-014 | Duplicate detection | **Partial** | Only web chapter URLs (`addFromChapter`); file imports unchecked | J |
| FR-015 | Font family / spacing | **Partial** | Text size and theme mode exist; no font or spacing | K |
| FR-016 | Edit title and author | **Partial** | Rename exists; no author field | L |

## P2: expanded
| ID | Requirement | Status | Evidence / gap | Task |
|---|---|---|---|---|
| FR-017 | Whole-novel download | **Not built** | Listed as not built in HANDOFF.md and the plan doc | M |
| FR-018 | Resume interrupted downloads | **Not built** | Depends on FR-017 | N |
| FR-019 | Scanned PDF OCR | **Not built** | `pdf_book.dart` refuses scans on purpose | O |
| FR-020 | Listening statistics | **Uncommitted** | `ListeningStats`, `StatsScreen` | Review and release (P) |
| FR-021 | Library backup/restore | **Not built** | | Q |
| FR-022 | Recent activity | **Partial** | "Recent" sort and Continue carousel; no history list | R |
| FR-023 | Language voice defaults | **Not built** | One global voice; Telugu books must be picked by hand | S |
| FR-024 | Audio cache integrity | **Partial** | Format and voice markers guard staleness; no check for truncated WAVs | T |

## Work in the tree that is not in this backlog
| Item | State | Notes |
|---|---|---|
| CleanDoc (hidden-text and watermark cleaner) and parse-template validator | Uncommitted | Wired into `LoadedChapter.build`, bumps `audioFormat` to 5, so it deletes every user's cached audio once on upgrade. Needs an explicit decision before release |
| UI redesign (theme, library screen, nav, mini player, settings) | Uncommitted, not mine | Pre-existing in the working tree at session start |
| Customization packs | Committed on branch `claude/packs-77948e` | Core only, no UI, adds `crypto` dependency |

## Dependencies
FR-018 needs FR-017. FR-010 needs the Book model (done). Whole-novel download (FR-017) needs a design for progress and storage first. FR-023 needs FR-010's per-book voice. FR-012 needs a decision on what "15 seconds" means with per-sentence audio.

## Acceptance criteria
Per task, in RELEASE_PLAN.md. Common to all: NFR-01 to NFR-06 hold, and the Definition of Done in DEVELOPMENT_PROTOCOL.md is met.

### Criteria for tasks that need building
- **E / FR-008:** lists each installed voice with its size; delete a voice and confirm freed space; shows generated-audio size and a clear button; a deleted voice in use falls back with a clear message.
- **G / FR-011:** a `.txt` file becomes a book with chapters split on headings or a single chapter; encoding detected (UTF-8, UTF-16, Latin-1) or a clear error; Telugu text works; a compat test for the new book kind or reuse of an existing kind.
- **H / FR-012:** buttons skip back/forward by about 15 s of audio across sentence boundaries and chapter ends; position saved correctly; never leaves the player index inconsistent.
- **I / FR-013:** add, list, jump to, delete bookmarks per book; survive restart; the automatic chapter marks are unchanged.
- **J / FR-014:** importing the same file or URL again offers to open the existing book, with no second copy unless the user insists.
- **K / FR-015:** font family and line spacing apply to the reader and persist; defaults identical to today.
- **L / FR-016:** edit title and author; saved; old shelves load with an empty author.
- **M, N / FR-017/018:** download chapters of a web book with progress; cancel; resume after kill; no duplicate chapters; chapters readable offline.
- **O / FR-019:** scanned pages OCR through the existing photo pipeline with page numbers on failure; offline fallback kept.
- **Q / FR-021:** export library metadata and positions to a file and restore it; restoring never deletes audio or books silently.
- **S / FR-023:** a Telugu book picks a Telugu voice by default, overridable per book.
- **T / FR-024:** truncated or zero-length WAVs are detected and regenerated, with a log line.
