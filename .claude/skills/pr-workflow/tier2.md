# Tier 2: what automated tests cannot show

Moved word for word from `SKILL.md`, "Tier 2". The rules are unchanged. What no automated test can observe in this project, and the test
targets it does not have yet, are in `project-profile`, `tier2.md`.

The user-visible behavior of a change (a screen, a view state, a navigation, a notification text), on each platform it touches, is
validated by automated tests: unit, integration and UI tests (the project's testing skill), not by a human on a device. The agent has no device
and never runs the feature on one itself. A human check is listed only for one of these
reasons:

1. **No automated test can observe it.** What that is depends on the project's hardware, system dialogs and outside services that every
   test replaces with a fake or cannot see (this project's list: `project-profile`, `tier2.md`), and a human judgement of visual design
   against the approved design.
2. **A test seam or test target that does not exist yet.** It must be tracked by a
   queued PR or a `BOARD.md` record ("Board", rule 1) that the PR names.
3. **The single final smoke check of a finished end-to-end feature**, after all its automated
   tests passed. It is a smoke check, not the validation.

For each human check the PR gives the behavior, the reason (1, 2 with its PR, queue entry or
record, or 3) and the exact steps. For docs-, test-, CI- or skill-only changes, say plainly that nothing
user-visible changes (this repository's examples: `project-profile`, `history.md`).
