# Reader typography and interface: audit (before items 6 and 7)

Taken from `main` at 0.6.0+15. Nothing here was rebuilt; the work extends it.

## What already existed
| Area | Where | State |
|---|---|---|
| Reader text sheet | `lib/ui/widgets/text_settings_sheet.dart` | Face dropdown (4 bundled faces), size 14-30, line spacing 0.8-1.4, wide-margins switch, highlight strength, 5 backgrounds, live EN+TE preview |
| Settings keys | `lib/services/settings.dart` | `readerFont`, `readerBackground`, `textSize`, `lineSpacing`, `wideMargins`, `highlightStrength` |
| Faces / palettes | `lib/ui/theme.dart` | `readerFontOptions`, `readerBackgroundOptions` (night, paper, sepia, sage, black), `reading()` with Telugu fallback families |
| Reader screen | `lib/ui/reader_screen.dart` | AppBar (close, title, chapters, overflow menu), progress bar, chapter text with per-sentence highlight, collapsible transport sheet (scrubber, prev/next chapter, prev/next sentence, play, chips for speed/Aa/voice/save), "Back to current" pill, wide layout with a 320 dp chapter pane, keyboard shortcuts |
| Auto-scroll | `_followSentence` | Follows the spoken paragraph; paused for 6 s after a manual scroll |
| Chapter list | `_showChapters` sheet / `_chapterPane` | Plain `ListView`; the lazy, searchable `ChapterIndexList` exists but only the book screen uses it |

## Gaps (what items 6 and 7 add)
- No imported fonts; no paragraph spacing, alignment or graded margins; the reading width was capped only with "wide margins".
- Reader chrome is always visible; no distraction-free mode; chapter list in the reader had no search.
- Text settings were spread over a long sheet.

## Constraints kept
- Typography is display-only: sentence splitting, utterances, highlight offsets and cached audio are untouched, so `Library.audioFormat` is not bumped.
- Old `settings.json` loads: all new keys are optional with defaults (`readerMargin` falls back to `wideMargins`).
- One `AudioPlayer`; no change to playback, notification or background code.
