# Development protocol (read before any task)

Every task: one feature, one complete outcome, nothing unrelated.

1. **Read first:** AGENTS.md, PRODUCT.md, HANDOFF.md, docs/SDLC/*. Check `git status` and `git log`; do not build on top of unrelated uncommitted work, and never stash or discard it.
2. **Check it is not already built.** Several backlog items turned out to exist. Verify in code before writing any.
3. **State the plan before coding:** objective, requirements, files expected to change, approach, acceptance criteria, regression risks.
4. **Implement only that task.** No refactors, no new dependency without a reason, no audio-format bump unless the task changes speech text.
5. **Test:** new tests for the feature and its edge cases, `flutter analyze`, `flutter test`, and the Windows smoke test for UI/playback changes. Report exact results. Never claim a test passed unless it ran.
6. **Mark device-only checks** (background play, share intent, ML Kit, notifications) as "awaiting device verification".
7. **Review the diff** for accidental changes. Integrate only this task.
8. **Release** only when the owner asks: bump `pubspec.yaml`, update `changelog.md`, build APK and Windows, keep the previous build, tag. Do not publish.
9. **Report:** feature, requirements met, files changed, tests and results, regression checks, limitations, version, artifacts, manual testing still needed.
10. Stop. Do not start the next task.

## Definition of done
Works end to end; tests pass; no new analyzer issues; existing playback, resume and library data unaffected; data survives restart; Android and Windows both considered; docs and changelog updated; device-only items clearly marked.

## Production safety
Never change saved-data schemas without defaults and a compat test. Never delete user data on upgrade. Never invalidate cached audio unnecessarily. Never work directly on `main` while experimenting. Keep a tagged, buildable baseline for rollback.
