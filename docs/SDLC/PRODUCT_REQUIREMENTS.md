# Product requirements

**Product:** LN Audiobook (UI name "Audiobook", package `com.personal.audiobook`).
**Purpose:** turn web novels, ebooks, PDFs and photographed pages into private, offline-voiced audiobooks.
**Users:** the owner (English and Telugu). Wider audience is unknown (PRODUCT.md).
**Platforms:** Android arm64 (primary), Windows (secondary). No iOS.

## Constraints that apply to every requirement
1. All speech is generated on-device (sherpa_onnx); `just_audio` stays the only player; one `AudioPlayer` (AGENTS.md rule 3).
2. All data stays on the device. Optional Anthropic API use is user-supplied and must keep an offline fallback (AGENTS.md rule 7).
3. `Book` JSON stays backward compatible, guarded by `test/library_compat_test.dart` (rule 2).
4. `Library.audioFormat` is bumped only when speech text or splitting changes (rule 1). Never invalidate cached audio otherwise.
5. The AI never returns story text (rule 6).
6. Android and Windows both keep working (rule 12).
7. Release builds are signed with the debug key; do not change signing without a migration plan (rule 11).

## Functional requirements
IDs match FEATURE_BACKLOG.md, which holds status, priority, dependencies and acceptance criteria. Requirements are written there once, to avoid two copies drifting apart.

## Non-functional requirements
| ID | Requirement |
|---|---|
| NFR-01 | `flutter analyze` introduces no new issues; `flutter test` introduces no new failures. |
| NFR-02 | A new field on `Book`, `Settings` or any saved file has a default and a compat test. |
| NFR-03 | Saved files are written to `.tmp` then renamed. |
| NFR-04 | Errors shown to the user are plain English; never a stack trace in the reading surface. |
| NFR-05 | Logs and diagnostics never contain API keys or full chapter text. |
| NFR-06 | Anything that only a physical phone can verify is marked "awaiting device verification", never "verified". |
