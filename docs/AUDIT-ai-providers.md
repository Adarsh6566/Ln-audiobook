# Audit: the Claude-only AI integration (before multi-provider work)

Written first, before any provider code, against `main` at 0.7.2+18. Section
"What changed" at the end records how each finding was resolved.

## 1. What depends on Claude

Three optional features, all built straight on Anthropic's Messages API with
no shared code (each had its own endpoint constant, headers, retry loop and
error mapping, copy-pasted three times):

| Feature | File | Model (hard-coded) | What it sends | What it needs from the model |
|---|---|---|---|---|
| Chapter finding (which numbered blocks of a web page are story text, plus next/previous links) | `lib/web/ai_finder.dart` (`AiChapterFinder`), used by `lib/web/chapter_extractor.dart` | `claude-haiku-4-5` | Page URL, tab title, numbered block previews (80-150 chars each, at most 1500 blocks), up to 40 navigation links | Structured JSON (schema). Reply is block ranges and links only, never story text (AGENTS.md rule 6) |
| Photo page reading (OCR) | `lib/books/page_reader.dart` (`AiPageReader`), used by `lib/ui/photo_import_screen.dart` | `claude-opus-5-5` | The photo itself (base64, <= 5 MB) | Vision + structured JSON. This one *does* return page text: it transcribes the printed page |
| Web search for a novel ("Still can't find it?") | `lib/search/ai_web_search.dart` (`AiWebSearch`), used by `lib/ui/find_book_screen.dart` | `claude-opus-5-5` | The user's search query | Server-side web search tool, multi-turn (`pause_turn`), final text holding a JSON object |

Offline fallbacks (AGENTS.md rule 7) already exist and must stay: the
heuristic extractor for chapter finding (`ChapterExtractor` falls back and
adds a note on any `AiFinderError`), ML Kit `OnDevicePageReader` for OCR
(Android only), and nothing for web search (the card is simply hidden without
a key).

## 2. Where the key is stored and how it flows

* `lib/services/settings.dart`: `Settings.apiKey` (plain `String?` field held
  in memory), `hasApiKey`, `setApiKey`. Stored in `flutter_secure_storage`
  under the single name `anthropic_api_key`; never in `settings.json`
  (confirmed by reading `_save`). A read failure is swallowed (the key just
  has to be re-entered).
* The key is *copied into the feature objects*: `AppServices.extractor()`
  builds `AiChapterFinder(settings.apiKey!)`, `find_book_screen` builds
  `AiWebSearch(settings.apiKey!)`, `photo_import_screen` builds
  `AiPageReader(settings.apiKey!)`.
* UI gating is `settings.hasApiKey` in `add_link_screen`, `find_book_screen`
  and `photo_import_screen` (enable/disable AI buttons, show tips).
* `lib/ui/settings_screen.dart` "Smart features": one text field (show/hide),
  Save, Remove, a "Key saved / Not set" chip and a fixed cost note. The
  field is pre-filled with the **full key** on screen open (so the key is
  shown in clear text as soon as the eye icon is pressed, and a copy lives in
  a `TextEditingController` for the lifetime of the screen). There is no
  masking, no connection test and no model choice.
* No logging of the key was found (`PlaybackLog` is not used by the AI
  code). Error text interpolates `$e` from network exceptions and the
  provider's `error.message` from non-200 responses unredacted; a provider that
  echoes a key fragment in its error message (OpenAI does) would have shown
  it in the UI.

## 3. Request formats used today (Anthropic Messages API)

All three: `POST https://api.anthropic.com/v1/messages`, headers
`content-type: application/json`, `x-api-key: <key>`,
`anthropic-version: 2023-06-01`.

* Chapter finding: `model`, `max_tokens: 1024`, `system`, one text user
  message (string content), `output_config.format = {type: json_schema,
  schema}`. No beta header, no fallbacks. 60 s timeout, one retry (network
  error immediately; 429/529/5xx after 2 s).
* OCR: `max_tokens: 16000`, user content = `[image(base64 source),
  text]`, `output_config = {effort: low, format: json_schema}`,
  `fallbacks: default` plus header `anthropic-beta:
  server-side-fallback-2026-07-01`. 120 s timeout, up to two retries with
  exponential delay. Photos over 5 MB are refused before sending.
* Web search: `max_tokens: 16000`, `tools: [{type: web_search_20260209, name:
  web_search, max_uses: 6}]`, `output_config.effort: low`, `fallbacks:
  default` + the same beta header, 180 s timeout, no retry; loops up to three
  rounds while `stop_reason == pause_turn`, echoing the assistant content back.
* Responses: `content[]` blocks of `type: text` joined; `stop_reason`
  `refusal`/`max_tokens` treated as failures (finder, OCR).
* Error mapping (copied three times, slightly different each time): 401 ->
  key rejected, 402 -> out of credits, 403 -> not allowed to use the model,
  429 -> too many requests, 529 -> overloaded, otherwise "HTTP n".

## 4. Problems this exposes for a provider-independent design

1. Provider logic (URL, auth header, body shape, response shape, error
   semantics) is inside feature classes; adding a provider would mean
   rewriting all three.
2. Model ids are constants; the user cannot choose or replace a model.
3. A single key slot, a single provider, no per-feature choice.
4. Features cannot ask "can the configured model do vision / structured
   output / web search?"; they only know "key present".
5. Error classes differ per feature (`AiFinderError`, `PageReadError`,
   `SearchError`) and messages hard-code "Anthropic".
6. The key is shown unmasked in the UI and error text is not redacted.
7. UI copy (Find a book card, photo import card "Claude", Add link tip,
   Settings) names Anthropic/Claude.
8. Tests (`test/chapter_extractor_test.dart`) construct
   `AiChapterFinder('sk-test', client: ...)`, i.e. they pin the old
   constructor; they need a new seam.

## 5. What changed (resolution)

* New `lib/ai/` layer: provider-independent `AiService` interface, typed
  `AiError`s, `AiProvider` adapter interface, one adapter per provider, key
  store, config model. Features now call `AiService` with an `AiFeature`;
  they know nothing about vendors.
* Key storage: unchanged location for Claude (`anthropic_api_key`, so no
  migration step can lose it and a downgrade still works); other providers use
  `ai_key_<id>`. All in `flutter_secure_storage`. Keys are read on demand,
  only a masked form (last four characters) is kept in memory for display.
* Config (active provider, per-provider model, per-feature overrides) lives
  in `settings.json` under an optional `ai` object. Absent = defaults =
  Claude active, which reproduces the old behaviour exactly: with no model
  chosen, each feature uses the model it always used (Haiku 4.5 for chapter
  finding, Opus 5.5 for OCR and web search).
* The three feature classes keep their parsing/prompt logic, drop their HTTP
  code, and the model/prompt/JSON-schema stay with the feature.
* Rule 6 preserved: the chapter-finding schema and parser are unchanged, they
  still accept only indices and links. Offline fallbacks untouched.
* `Library.audioFormat` and Book JSON are untouched (no speech-text change).
