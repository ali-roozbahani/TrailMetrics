# This repository's precedents for the method's rules

Read from `tm-pr-workflow`. The rules are there; this file holds the PRs of this repository that the method skills named as examples,
word for word. A history line that gives the reason of a rule and holds a rule word stays in the method skill where it is.

From `tm-pr-workflow`, "Branching":

- Use the name from the task's `Branch:` line. If it uses any other prefix (`docs/`, `ci/`,
  `fix/`, ...), switch to the closest allowed one and say so under "Assumptions" in the PR.
  Precedent: #35 was asked for `docs/...` and used `chore/...`.
- Slug: lowercase, hyphenated, describes the change (`chore/fix-gate-test-coverage`,
  `bugfix/route-reset-profile-refetch`).

From `tm-pr-workflow`, "Boundaries", the rule on third-party dependencies (its whole text: `SKILL.md` of this skill, "Skills"):

- #34 hit this and
  reported it rather than adding `sqlite-bundled`'s JVM artifact.

From `tm-pr-workflow`, `retry-budget.md`:

- The budget covers only the local gate loop. It does **not** cover:
  - Review feedback on an open PR. Each requested change is a new commit on the same
    branch, with its own gate run (#31 and #35 each got a second commit this way).
  - Follow-up PRs. #33 → #34 → #35 and #36 → #37 were chains where a PR's findings or a
    reviewer's correction led to a new, separately scoped task. None of them was a gate
    failure: all of #30–#37 were green in CI on the first run.

From `tm-pr-workflow`, `tier2.md`:

- For docs-, test-, CI- or skill-only changes, say plainly that nothing
  user-visible changes (see #32, #35).

From `epic-orchestration`, `decisions-history.md` ("Added on 2026-11-19", "The review is told what the plan names"), the two places
that named this project before S9b of `docs/epics/neutral-workflow.md`, word for word:

- "a change of what Swift sees or of an `@Throws` (item 6)"
- "the first epic's S4 edit of a `tm-android` sentence prints `none` (measured)"
