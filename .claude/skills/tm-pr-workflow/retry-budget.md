# Retry budget (2 fix attempts)

Moved from `SKILL.md`, word for word except the references that now name this skill's files: the section "Retry budget (2 fix attempts)". It is still cited as `tm-pr-workflow`, "Retry budget". Since 2026-12-03 a stop in the gate's groups (a) and (b) does not count (first bullet). The two bullets that named this project's tools, and the PRs that show the budget's limits, are in `project-profile` (`gate.md`, "The tools' rules of the retry budget and of the gate's environment"; `history.md`).

## Retry budget (2 fix attempts)

- Which stops count (owner decision of 2026-12-03, with the stop at the first failed step). A gate run
  that stops in group (a) or (b) of `scripts/pre-push-check.sh` (the repo checks, the script self-tests,
  the static checks: before any test or build) is not a fix attempt and does not use the budget. A
  `scripts/pre-push-check.sh --static` run is never an attempt.
- A stop in group (c) or later (a test, a build, a UI test) counts as before: one attempt = a change aimed at that failure, then a full re-run of
  `scripts/pre-push-check.sh`. The first run doesn't count. If the gate is still red after
  the second counted fix attempt, **stop**: don't push, and report which step fails,
  the relevant output, and what each attempt changed. Then wait.
- What the engine's header says of the stops between (b) and (c): it exempts a stop in (a) or (b) and any `--static` run, and nothing
  else. The checks before the long steps stop on a problem of the machine, which is an environment failure (below). Group (w), the diff
  checks (`gate wiring` and `second project` in this project), runs after them and before (c); the header does not name a stop in it either way, and a
  `--static` run never reaches it. A stop in group (w) counts as one of the gate's two fix attempts (owner decision of 2026-12-15).
- Every stop-and-report, and the final report of a run, has the shape in `tm-agent-loop`, "Report".
- Environment failures are not attempts. Report them right away rather than working
  around them: a tool that is not installed, no device or simulator, a build daemon or network
  error, a failure that reproduces on a clean `main`.
- Never "fix" a gate failure by editing a lint or static-analysis configuration, adding a suppression,
  excluding a test or skipping a step. That trades a gate
  failure for a boundary violation (see "Boundaries", `SKILL.md`).
- The budget covers only the local gate loop. It does **not** cover:
  - Review feedback on an open PR. Each requested change is a new commit on the same
    branch, with its own gate run.
  - Follow-up PRs: chains where a PR's findings or a reviewer's correction led to a new, separately scoped task.
  - CI going red after a green local gate. That shouldn't happen (see "Where enforcement and history differ from the rules",
    `SKILL.md`). If it does, follow `tm-agent-loop`, section 6 (`watching-ci.md`) (a fix is a new commit through the
    gate, at most 2 such CI-fix rounds per PR; a flake is re-run once through the script)
    instead of iterating against CI.
