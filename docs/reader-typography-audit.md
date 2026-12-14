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

## What was built
**Item 6 (fonts and typography)**
- `lib/reader/font_validation.dart`: pure check of the bytes (magic, table directory in bounds, required tables, `head` magic, 16 MB cap); `.woff` and `.ttc` get their own message.
- `lib/reader/custom_fonts.dart`: `CustomFontStore` copies the file to `<support>/fonts/<id>.ttf|otf`, keeps `fonts/index.json`, registers each font with `FontLoader` under the unique family `custom_<id>`, loads lazily after a restart, and marks a font "broken" instead of crashing when the engine refuses it. Flutter cannot unload a family, so a deleted font disappears from the list at once and from memory at the next start.
- Selection is `Settings.readerFont = 'custom:<id>'` (an existing string key). If the font is deleted, broken or still loading, the default face is drawn.
- `lib/ui/reader_typography.dart` turns settings into one display value; `readingFallback` (Telugu serif/sans, Literata, symbol fonts) is the glyph fallback chain for every face.
- New optional keys: `readerMargin` (0-3, derived from `wideMargins` when absent), `paragraphSpacing` (0.5-2.0), `textAlign` (`start`/`justify`).
- `FontManagerSheet` (list, preview, select, rename, delete, add) and the regrouped `TextSettingsSheet`.

**Item 7 (reader interface)**
- `lib/ui/widgets/chapter_view.dart` owns the chapter text, auto-scroll and "Back to current" (testable with a fake speaker); `lib/ui/follow_policy.dart` decides when a scroll is needed.
- `ReaderScreen` keeps controller wiring, top bar, focus mode, transport and chapter list.

## Not covered
- Phone-only: file picker and font rendering on Android, immersive system bars, touch feel. Awaiting device verification.
- Windows run: see the changelog entry for what was compiled or run.
- `Library.audioFormat` is deliberately unchanged: nothing here alters text-to-utterance splitting.
