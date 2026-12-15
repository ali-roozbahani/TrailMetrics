# Calls this skill made that the retired workflow doc didn't

Read from `SKILL.md`, "Where this skill made calls the retired workflow doc didn't". The rules are there; this file holds the list,
and, at its end, what the epics that have run confirmed or corrected ("What the runs confirmed").

Recorded so that the epics that run can confirm or correct them:

- Branch naming `feature/epic/<slug>` and sibling subtask branches: the retired workflow doc
  named no convention. It was first thought that `ci.yml`'s `feature/**` trigger forces the prefix; that trigger filters the base branch of a pull request, so it forces nothing, and the prefix is the branch-type rule of `tm-pr-workflow`, "Branching" (corrected 2026-11-19).
- (Superseded 2026-11-19, see below.) Protection for epic branches through a single ruleset: the retired workflow doc
  predated required checks on `main` and said nothing about epic branches.
- (Superseded 2026-11-19, see below.) Subtask merges into the epic branch: the retired workflow doc only forbade merging into
  `main`. Decision 5 of `docs/epics/agentic-dev-loop.md` now lets an agent merge them under
  `tm-agent-loop`'s conditions; the human merges every other subtask PR.
- The plan lives in `docs/epics/<slug>.md`: the retired workflow doc said the plan must be
  reviewed, not where it goes.
- "Ready" means the dependency is merged, not just its PR opened.
- Merge commit for epic → `main`, where every other PR is squash-merged.
- Parallel subtasks run in linked worktrees, which the gate and hook support since #40
  (verified 2026-09-29, see "Isolation", `spawning-subtasks.md`), with a default cap of two concurrent subtasks
  to limit build contention. An earlier version of this skill said the gate/hook
  probably broke in worktrees and made sequential the default; that was true before #40.

Added on 2026-11-19, when the skill was read against the first epic's plan (`running-an-epic.md`):

- The plan is on `main` (merged by the owner, which is the approval) before the integration branch exists. Earlier text had the plan itself as the first commit on the epic branch.
- A subtask worker is an `implementer` that the orchestrator integrates. The earlier text had a subtask agent that opened its own PR, which the push hook (a recorded local review of the commit),
  the depth lock on subagents and `tm-agent-loop`, "Never", do not allow.
- The command "run the epic `<slug>`" starts or resumes a run. An epic run does not use the local PR queue, and the queue must be at `DONE` or only waiting for the owner when an epic starts.
- **The owner's decision of 2026-11-19: a subtask is not a PR, and the first run tests it.** Each subtask is built by its worker, taken in by the orchestrator, reviewed and gated locally, and merged locally into the integration
  branch (a merge commit with the trailer `Epic-Subtask: <id>`). There is no per-subtask PR and no per-subtask CI. When every subtask is merged, the branch is reviewed and gated as a whole, pushed once, and one PR
  `feature/epic/<slug>` into `main` is opened; CI and the CI reviewer run on it, and the owner reviews it and merges it with a merge commit. The reasons the owner gave: the local merge and the local gate are much faster than
  GitHub's CI, so a CI run per subtask mostly buys waiting; one CI run on the final PR is enough and necessary; and the owner is asked to review and merge one PR, not several. It is a **hypothesis**, not a settled fact:
  the first run records the wall time of each local review and gate and of the CI run, what CI or the CI reviewer found that the local checks had not (or the reverse) and every flake (`running-an-epic.md`, "Evidence"),
  and the owner changes his mind if the evidence says he is wrong.
- The ruleset for `feature/epic/*` is not used and may not be active: it requires a pull request and passing checks for every update of the branch, so a fix pushed to the open epic PR after a red CI would be refused. The owner
  deletes it himself; the pre-flight stops the run if one applies; the orchestrator never touches a ruleset. (The first version of the owner's ruleset had also been created with a check name that no job has.)
- The state of a run is the integration branch (a merge commit per subtask, with its trailer) and a run record outside the repository (`<state_dir>/epics/<slug>/keep-run.log` and `keep-notes.md`), so the same sentence resumes a stopped run in a
  new session on the same machine. The integration branch is local until the one push, which is not made as a backup, and a lost clone loses the unpushed work.
- The epic's board changes and the plan's `Status` are the last commit of the integration branch and travel in the epic PR; there is no final board PR and no extra human merge.
- The local review's base was the merge-base with `origin/main`, which made a subtask's review see the whole epic diff so far (resolved on 2026-11-21 after the first run: `scripts/local-review-prepare.sh --base feature/epic/<slug>`, `subtask-merge.md`, "Review base").

Added on 2026-11-19, after a review of the local-merge flow for stops that the first run could predict:

- **A stop is resolved by a decision that rides in the command.** Before, "the same sentence resumes the run" would have run the local review of the same commit again, got the same escalation, and stopped again. Now the owner says the sentence again with the decision after it
  (or ahead of the stop, for one he expects); the run records it in `keep-decisions.md` with the subtask, the reviewed commit and the reasons, applies it to that subtask and commit only, once, and never decides for the owner.
- **A stopped subtask does not stop the run.** The run goes on with every subtask that does not depend on it, and ends with the report when nothing else is ready, so the owner who is away loses less.
- **The review is told what the plan names.** The reviewer escalates deleted or weakened tests (item 5), a change of what code in another language sees of a shared API (item 6) and a listed rule line (item 10) unless its `TASK` names the change. The subtask's draft description therefore has a "Named by the plan" part built from the plan's acceptance and contract,
  so a change the plan calls for does not stop the run. The rule-line check (`scripts/check-skill-rule-changes.sh feature/epic/<slug> HEAD`) is run first: the first epic's S4 edit of a sentence of a code skill prints `none` (measured), because the lines it rewrites hold no rule word.
- **`main` comes into an open epic PR only by a local merge that is reviewed and gated** (never GitHub's "update branch", whose merge commit no local check saw), and a resume on an open PR does only what is due.

Added on 2026-11-19, from the check of whether an epic push and its PR start two CI runs:

- `ci.yml` had `push` on `main` and `feature/epic/**` and `pull_request` on `main` and `feature/**`. An epic branch that is pushed and then has a PR opened, or is pushed again with a PR open, starts a push run and a pull-request run for the same head commit, and their
  concurrency groups differ (`ci-CI-<sha>` against `ci-CI-<PR number>`), so nothing dedupes them. The push trigger for epic branches existed for subtask PRs that merged into an integration branch; with local merges it has no use. It is removed, so an epic PR has one set of required checks per push. The first run's Evidence counts the CI runs on the PR head.

## What the runs confirmed

Five epics have run, each with its plan under `docs/epics/` (`Status: done`) and its integration branch:
`route-completion-to-domain.md` (the first, 2026-11-20, PR #364), `session-ended-by-itself-notification.md`,
`gate-speed-and-live-activity-flake.md`, `locale-formatted-metrics.md` and `theme-tokens.md` (PR #615, merged with a merge commit
on 2026-12-12). Their run records (`keep-run.log`, `keep-notes.md`) are outside the repository; the findings that changed this skill
are in the plans, in `LEARNINGS.md` and in the sections above. What they showed of the assumptions above:

- **Confirmed: a subtask is not a PR.** The runs built each subtask with a worker, reviewed and gated it locally and merged it locally
  with its `Epic-Subtask: <id>` trailer (`git log --grep='^Epic-Subtask: '` lists them), and the epic went to `main` as one PR. The
  decision stands; it is the flow of `running-an-epic.md`.
- **Confirmed: an integration branch with a merge commit at its head is pushed and merged into `main` with a merge commit**
  (the merge of #615 keeps the subtask merges in `main`'s history).
- **Corrected by the first run:** the gate's result read from a wrapper's exit code (now the gate's own `GATE_EXIT <n> HEAD <sha>`
  line, `scripts/gate-result.sh` and `scripts/epic/merge-subtask.sh`), the review base of a subtask (`--base`), the protected files a
  report did not name (`scripts/epic/check-report.sh`) and a device log that the next run cleared (`scripts/epic/keep-device-log.sh`):
  `LEARNINGS.md`, "The first epic run: a gate result read from a wrapper, a review that could not judge, a log that was cleared". Its
  two defects that passed every review and test gave the plan's "Responsibilities moved" (`plan-format.md`), and its two subtasks that
  were red alone gave "Subtasks with an interim state" (`gate_with`).
- **Corrected by `session-ended-by-itself-notification`:** the later subtask of a `gate_with` pair needed a full gate of its own for a
  tree the gate had already passed; it is now merged on the combination's gate pass (`--gated-at`, `subtask-merge.md`, step 7).
- **Corrected by `theme-tokens`:** a session that entered a linked worktree was told not to `cd` back to the clone, which stopped the run;
  the orchestrator's session now stays in the main clone, and the review tree is a repository of its own (`spawning-subtasks.md`,
  "Isolation"; `LEARNINGS.md`, "A linked worktree keeps the session").
- **Parallel workers in worktrees:** the workers ran in the worktrees of `scripts/subagent/worktree.sh`, and `take` brought their commits
  into the subtask branches; the gate ran in the main clone only, as "Isolation" says. The open points of `worktree-isolation.md` that
  this did not touch stay open there.

