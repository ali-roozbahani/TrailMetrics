---
name: agent-loop
description: Use for every run that ends in a PR, a named task or a board pick ("take the next task", "work the board"). Covers one run from picking the record with scripts/check-board.sh --next (only a run without a named task) to its merged PR and the PRs of its follow-ups, worked through the local PR queue (scripts/queue/), with the PRs that need the human handed over and reported — implement, protected-path check, local review and its fix budget, gate, push, PR, watching CI (a failed job, its one re-run), the merge conditions, auto-merge, after-merge cleanup, the queue cycle (queue.sh next, watch-prs.sh, the read of main's recent runs before each merge, the owner wait), and when to stop and report. Not for the per-PR rules themselves (see pr-workflow) or for epics (see epic-orchestration).
---

# Agent loop

One run takes one task, named or a board record, to a PR, and every follow-up it finds that the
agent can do to a PR of its own, through the local PR queue (section 9, `queue.md`). The rules for
each step live in other skills; this skill gives the order, the decisions between steps and the
merge conditions. The merge conditions are the plan's Decisions 5 and 7
(`docs/epics/agentic-dev-loop.md`); among the skills they are written down only here.
What is true for this project only (its accounts, required check, build jobs, platforms, secrets files, measurements and GitHub
settings) is in `project-profile`; the sentences of this skill that named them are kept there word for word.

## Requirements

- macOS for the local gate, the heavy-run lock and the hooks.
- GitHub as the host, with `gh` logged in as the bot account (`bot_login` in `config/workflow/project.json`), `jq` and `python3`.
- A default branch named `main`.
- The settings in `config/workflow/` that this skill's scripts read: `project.json` (`owner_login`, `bot_login`, `workspace`,
  `state_dir`, `reviewer_agent`, `worker_agent`, `required_checks`, `platforms` with their build jobs and UI suites, `secret_files`,
  `shared_daemons`), `scope.json` and `gate-steps.sh`. A setting that cannot be read never reads as green, merged or allowed: the
  scripts stop (fail closed).

## Topic files

Read each file when the run reaches its topic, not before. Section numbers and headings are unchanged, so a
reference to `agent-loop`, section N, is found in this file or in the file named here.

| File | Read it when |
|---|---|
| `watching-ci.md` (section 6) | right after the first push of a PR branch, and after every later push: waiting for the checks, a failed job, its one re-run, the timeouts |
| `merge.md` (section 8, "Auto-merge", "After-merge cleanup") | before every merge: the six merge conditions and their commands, the Merge check comment, the cleanup |
| `queue.md` (section 9 in detail, "The full UI run on main") | whenever a queue entry is added, built, pushed or reported, and at the queue's `DONE` |
| `subagents.md` | before any subagent is started |
| `denied-commands.md` | when the permission classifier denies a command |


## Preconditions

Do the start-of-run steps of `pr-workflow`, "Before starting" (login, clean tree, `main`
pulled, merged branches deleted, `fetch --prune`).

Then, before any new work, run `scripts/dev/clean-agent-workspace.sh` and say in the report how many
files it removed: it prints its one summary line, and `--verbose` adds a line per deleted, trimmed or unknown entry. It also runs by itself whenever `queue.sh set` records an entry as merged or dropped, so a
long queue session cleans as it goes; it deletes loose files of any name once they are over 3 days old, never
state and never what an open entry uses (`clean-agent-workspace.sh`, header). A file you want kept for good
starts with `keep-`.

A run whose gate will run a platform's steps needs that platform's git-ignored secrets file (`secret_files` in
`config/workflow/project.json`; this project's: `project-profile`, "Git-ignored files") in the clone. The gate checks that it exists and stops at once if it is
missing; the agent never reads or creates it, and stops and reports instead.

## One task per run

A named task skips only section 1: after "Before starting" and the work it goes through
sections 3 to 9, Auto-merge, After-merge cleanup, Stop and Report exactly as a picked one.
The one part of section 1 that still binds it: a named task that names a record of a roadmap step (its `Roadmap step`
field in `BOARD.md`) is not the owner naming the step. The run does not start it until the owner's own message names that
step id, and until then reports that it waits for the owner.

The task is done when its PR and every PR queued from it are merged, handed to the owner, or left
unpushed behind a PR handed to the owner. A run
ends at the queue's `DONE`, when the owner wait runs out, when its context runs low, or at a stop
condition (section 9). When the context runs low, the run finishes the current entry, reports, and leaves
the other entries in the queue file for the next session (`queue.md`, "A new session"). A
session continues from `scripts/queue/queue.sh show` and GitHub, never from memory. The next
task is a new run; the human clears the session between runs.

## 1. Pick (only a run without a named task)

```bash
scripts/check-board.sh --next
```

- A record that the project plans like an epic (`project-profile`, "Board"), or an epic with no plan on `main` approved by the owner: don't code. Write the plan for
  the human to approve (`pr-workflow`, "Board", rule 0) and stop.
- An epic whose approved plan is on `main`: run it only on the owner's command "run the epic `<slug>`", by
  `epic-orchestration` (`running-an-epic.md`), which is a run of its own and does not use the queue. Without that
  command, report that the epic waits for it and do not start it.
- A record that is unclear, or whose Done when contradicts the code: stop and report.
- A record of a roadmap step (its step id is in `docs/roadmap.md`): only once the owner has named that step to start
  (`docs/roadmap.md`, "How a step starts"; the owner's own message names the step id, for example "start P2"; a board pick, a queue entry, the existence of a record or a named task that names it is no naming: "One task per run"); until then report that it waits for the owner. The step's start is described
  in `design-folder`, "A delivery for a roadmap step", and its end in `pr-workflow`, `board.md`, rule 2.
- Otherwise the record is the task. Its Problem and Done when are what the PR description
  must cover; the reviewer's `TASK` is that description (section 4), and the `Board: -slug`
  line brings the record to it.

## 2. Implement

Follow `pr-workflow` from "Before starting" on: branch prefix and name, commits with
`git commit -F <file>`, Boundaries, "Docs follow the code you changed", the "Board" rules,
and the record deleted in its own commit. Load the code skills for the paths you touch.
Scope is the task (a picked record's Done when) and the same-subject fixes of that sweep, nothing
else.

## Subagents (tools of sections 2 and 4)

The main agent is the orchestrator: it, and only it, integrates (takes the commits in, runs the review and
the gate, pushes, opens the PR, watches CI, merges, works the queue). A subagent never does, and its work is
a claim: the diff and the gate decide. `subagents.md` has the rest, and is read before any subagent is
started: the `explorer` (an open-ended or large search, never a targeted lookup), the decision between
implementing yourself, one `implementer` and a split of at most 2, the procedure with
`scripts/subagent/worktree.sh` and the task file, heavy runs one at a time through
`scripts/heavy-run.sh`, and why nothing below the orchestrator spawns.

## 3. Protected paths

```bash
scripts/check-protected-paths.sh --base "$(git merge-base HEAD origin/main)"
```

A task may touch protected paths if its record says so or for a same-subject sweep fix; the
PR is then the human's to merge (say so in the report). Never touch a protected path as an
unrelated side effect.

## 4. Local review

First the project's measurement check, when it has one (`project-profile`, "Performance"): when it calls for a measurement, make it
now, as the project's performance doc says, so that a slowdown is found before the review and the gate.

Before the first review of a diff that changes a line of a skill or of a `CLAUDE.md`, list every copy of the changed text:
`grep -rn -F` of each changed sentence, or of a distinctive part of it, in `.claude/skills/` and every `CLAUDE.md` (the
"word for word" copies are mostly in `project-profile`, and a method skill can repeat a sentence of another), and update
every copy that must say the same before the review starts. The PR description names the copies found (or "none") next
to the sweep of `pr-workflow`, "Docs follow the code you changed". Why: a copy found by the reviewer costs a fix commit
and a second review. This step adds to the review and the sweep; it replaces neither.

Before the first review of any diff, search all docs for the names the diff removes or renames (owner decision of 2026-12-23):
read its removed lines (`git diff "$(git merge-base HEAD origin/main)"`), list each function, type, parameter, setting, command,
script, file and user-visible text that no longer exists under that name, and run `git grep -n -F -e '<name>' -- '*.md'` for each
one from the repository root, so that every skill page, `CLAUDE.md`, README and file under `docs/` is searched. Update each hit
that states the old name as current, within the bound of `pr-workflow`, "Docs follow the code you changed" (a hit beyond it
goes where that rule says); a record of past work, such as the plan of a finished epic, stays as it is. The PR description
lists the names searched and the hits left, or says "no name removed". Why: in #704 the first review found a skill page that still named a removed view and an
old parameter, which cost a fix commit and a second review. This step adds to the sweep and the review; it replaces neither.

Run `scripts/pre-push-check.sh --static` on the final HEAD and fix what it finds (the order and its reason: section 5).
Draft the PR description first (`pr-workflow`, "PR description", `commits-push-pr.md`; no `Reviewer findings`
yet), then run the `pr-reviewer` on the final HEAD as `pr-review`, "Orchestrator's part"
describes: `scripts/local-review-prepare.sh <draft>` fills the inputs and writes its message to a
file, the reviewer is started with the two-line prompt it prints, and
`scripts/local-review-record-verdict.sh` records the verdict. A hook (`scripts/claude-hooks/require-local-review.sh`) captures the
reviewer's own report when it finishes and refuses `git push` and `gh pr create` unless the report
of the commit that would be pushed has no `[blocking]` finding and a disposition for every
`[important]` one: write them with `scripts/local-review-gate.sh disposition <sha> '<disposition>' ...`
(one per finding, `fixed in <sha>` | `board record <slug>` | `queued <slug>` | `rejected: <reason>`,
section 8's reason rule; in an epic subtask's review also `fixed in a later subtask of epic <slug> subtask <id>: <phrase>`,
`epic-orchestration`, `subtask-merge.md`, step 5) before the push. A new commit needs a new review. A blocked push is reported with the hook's reason.

- `APPROVE`: continue.
- `CHANGES`, or blocking findings under `ESCALATE_TO_HUMAN`: fix them as a new commit and
  review again. That is one review fix attempt. The budget is **2 review fix attempts per
  PR**, separate from the gate's 2 counted fix attempts (`pr-workflow`, "Retry budget", `retry-budget.md`). If the
  third review still has a blocking finding: stop, don't push, report the findings.
- Notes and `[important]` findings never trigger another round; each `[important]` gets its
  disposition in the PR description (`pr-review`, "Orchestrator's part", step 5), and each note that
  is not a plain fact gets its `note:` line there (step 6). A note the agent decides to fix is a new
  commit, reviewed and gated like any other.
- `ESCALATE_TO_HUMAN` with no blocking findings: continue; the human decides.
- `NO_VERDICT` is never recorded: fix the cause and ask again. Environment problems are not
  attempts.
- An incomplete review is no verdict either (owner decision of 2026-12-22): `scripts/local-review-record-verdict.sh` refuses an
  `APPROVE` or `ESCALATE_TO_HUMAN` that does not name every changed file as read or as `cannot judge`, and names the first one
  missing. Ask the reviewer again on the same commit; it is not a review fix attempt. After 2 incomplete reviews of one
  commit: stop, don't push, report the files that stayed unread.
- A diff larger than one reviewer reads (`scripts/local-review-prepare.sh` says so in a `NOTE:` line) gets a split review
  (`--split`; `pr-review`, "A split review"): several reviewers, each with a fixed part of the files, accepted only when every
  part is complete, with the strictest verdict. It counts as one review in the budgets above.

## 5. Gate, push, PR

**The order is `scripts/pre-push-check.sh --static`, then the local review (section 4), then the full gate**
(owner decision of 2026-12-09). `--static` is the cheap check (the repo checks, the self-tests and the lint-type
steps; how long it takes: `project-profile`, `gate.md`, "The gate's cost, as measured here"); it is not a gate pass, but the full gate of the same commit and scope does not repeat it (`pr-workflow`, `gate-steps.md`). Why the review comes before the full gate: a
review finding costs a fix commit, and a fix commit makes every earlier full-gate run void, because a pass counts for
its one commit only; a full gate run before the review is then paid twice. The expensive part is the UI suites: in the
gate of #570 (iOS only) the iOS UI tests took 760 s of the 882 s its steps took, and in the gate of #568 (Android only)
the Android UI tests took 255 s of 313 s. The full gate enforces the order: it refuses to start (exit 1, before any
step) unless the verdict recorded for HEAD (`scripts/local-review-record-verdict.sh`) is `APPROVE` or
`ESCALATE_TO_HUMAN`; a verdict of an older commit, `CHANGES` or none refuses, and `--static` needs none
(`gate_review_precondition` in the gate). A fix of a red gate is a new commit, so it is reviewed again before the next
full run. The one gate run with no review of its own commit is the combination of an epic's integration unit, whose
halves are each reviewed on their own (`epic-orchestration`, `subtask-merge.md`, step 7): the gate accepts it, unless its own verdict is `CHANGES`, when the
review of each half allows it.

Run `scripts/pre-push-check.sh` until green within the retry budget (its result is its own last line, `GATE_EXIT <n> HEAD <sha>`), write the
gate result into the description, its last line quoted as printed, and run `scripts/check-pr-description.sh --final --head "$(git rev-parse HEAD)" <draft>`: the PR is created with its final text, the
description the local review read. (An epic's PR is the one exception: it opens as a draft while its gate runs and
gets its final text before it leaves draft; `epic-orchestration`, `running-an-epic.md`, step 4.5.) Then push and open the
PR with `gh pr create --base main --title "<PR title>" --body-file <file>` (`pr-workflow`,
"Tier 1", "Push and PR", "PR description"). A new commit needs a fresh review and a fresh gate run.

A diff that touches `.github/workflows/` is pushed like any other, as a PR (owner decision of
2026-11-15; it replaces Decision 1 of the agentic-dev-loop plan; the removal of CI's UI jobs is one such
change). The owner still merges it (a protected path), and still changes the branch protection and
`.claude/settings.json` alone. Two cases the owner pushes, not the agent: a diff that touches
`.github/workflows/pr-review.yml` (the file that held the reviewer's API key step, which a `pull_request`
run takes as it is on the PR head; the file was removed on 2026-12-09, and the guard's case for it stays until the
owner removes it), and a diff that adds a reference to `secrets` in any workflow file.
`scripts/check-workflow-guard.sh` is a gate step that fails on exactly these two, so the push hook, which
allows a push only after a passing gate, keeps them from being pushed. When it fails, do not push and do
not split the change to get around it: write the change as a patch file (`git format-patch` of the commit,
or a `git diff` of the file) in the workspace (`workspace` in `config/workflow/project.json`), and hand it to the owner with one line saying what it
does and which file it touches. No GitHub Environments with required reviewers are used for this (a click
for every push of every PR). A push
authenticates through the `gh` credential helper only: the push hook blocks any `git push` unless the
checkout's effective `credential.helper` list is exactly `!gh auth git-credential`, so no keychain login
can answer first. When GitHub refuses the push (the machine token has no `workflow` scope: "refusing to
allow an OAuth App to create or update workflow"), or a hook stops it, stop after the gate: report the
exact refusal and the exact change the owner has to make (the token's scope, the hook). Never work
around it: no other login, no `git -c`, no API call that writes the file.

## 9. The queue

How, with the commands: `queue.md`; the queue's rules: the header of `scripts/queue/queue.sh`.

- The task's PR is the first entry; every follow-up and drift the agent can do, found while building
  a task or in its review, is added to the end of the queue (`queue.sh add`) and becomes a PR of its own
  (`pr-workflow`, "Board", rule 1). The queue has no limit on open entries (owner decision of
  2026-11-27). An entry other than the task's own PR comes only from what the work or its review found, never
  from browsing for work.
  A follow-up that needs the owner is an entry too (`--kind owner`, its question in the report); once the owner
  has answered a question that was its only reason, it becomes an agent entry (`queue.sh set <slug> kind=agent`).
  When the owner wants to test or merge an entry's PR in person, it becomes an owner entry: `queue.sh set <slug> kind=owner
  owner_word='<the owner's sentence>'` (`queue.md`, "Reserved by the owner").
  Board instead: an owner-opened decision or design, an epic, an owner-opened sweep finding, a flake at count 3, the
  records of a roadmap step.
- Do what the first line of `scripts/queue/queue.sh next` says (a `MAIN_RED` line after it is a red run of `main`:
  stop before the next push and report it, `queue.md`, "The cycle"; `add` and `set` end with a `next:` line that is the
  same answer: follow it, not your own plan, so a second entry is built only while the first is
  pushed), and record every change of an entry's state with
  `queue.sh set` before the next action. At `PUSH`: merge `origin/main` when behind, then review
  and gate once. Never rebase, force-push or open a PR against a base other than `main`.
- **A PR of the queue is pushed only after the previous one is merged** (by the agent or by the owner)
  and the agent has synced with `main` (owner decision of 2026-11-26). While a PR waits for the owner, the
  agent may build the next entries locally but does not push them; once the owner has merged, it merges
  `main` into them, reviews and gates once, and pushes (`queue.md`, "Merge, hand-over and the read of main").
  The push hook enforces it: a `git push` or `gh pr create` of a queue entry's branch is blocked unless
  `scripts/queue/queue.sh may-push <branch>` allows it (`queue.md`, "The push hook").
- Wait in the background (section 6 for the pushed PR's checks, `scripts/queue/watch-prs.sh --wait`
  otherwise); never end the turn while a wait runs.
- Merge when the six conditions hold and the read of `main` right before it shows
  `unacknowledged-red=0` (one instant `scripts/main-ci-status.sh --recent 5`; a run still in
  progress is not a reason to wait, nor is a cancelled one (`unverified`, exit 5: reported, not a stop); an unacknowledged red run stops everything, as at the start of
  a task), else hand over with a fresh Merge check comment. A PR behind
  `main` from a merge outside the queue: merge `origin/main` locally, review, gate and push (`queue.md`, `BEHIND`);
  never GitHub's branch update. After the owner's "go on" for a red run of `main`, its fix or revert is the next
  PR: the entry `main-ci-red-<run id>`, added with `queue.sh add --first` (`queue.md`, "A red run of `main`").
- A PR handed to the owner and nothing left to build: wait at most 180 minutes, then report it with
  its number, review steps and merge method (`queue.md`, "The owner wait") and the entries not pushed yet.

## Stop and report

- The identity is wrong, or an environment failure.
- The gate's retry budget or the review fix budget is exhausted.
- The record is an epic with no approved plan or no owner command, or is unclear.
- A protected-path change the task did not call for.
- CI still red on the same SHA after its one re-run, the script refuses, a third failing push after
  2 CI-fix rounds (section 6).
- Anything that would need a force-push, an amend, a cancelled run (other than the old head's runs, through
  `scripts/cancel-head-ci.sh`, once a fix is decided) or reading a credential.
  A run cancelled because a newer push superseded its SHA is not that case: the checks of the
  CURRENT head SHA count, and an older SHA's cancelled run is expected.
- The read of `main` right before a merge shows an unacknowledged red run (section 9), or fails.
- A merge condition that is "no" is not a stop: the PR is handed over, and the queue builds
  but pushes nothing until the owner has merged it (section 9).

## Report

The final report to the human has three parts: Done, Not done, Not verified. It ends with the Workflow review below.

- Done: each item with the command run and what it printed (exit code, SHA, URL, counts),
  never a conclusion alone. Who pushed, and which SHA, branch or credential, comes from
  `git` or `gh` output of this run, not from memory.
- A check that did not run, or whose output was not read, is under Not verified, never
  shown as passed. A blocked or denied command is quoted (the message) and reported, not
  worked around.
- **For every PR, the local review's account** (owner decision of 2026-12-12): the verdict, then each
  `[important]` finding and each judged `[note]` with what was done (fixed in `<sha>`, queued `<slug>`,
  board record `<slug>`, skipped or rejected) and the reason in a few words. It says plainly when there were none.
- **The report stands alone**, because the owner often sends only the terminal report to the designer: no
  "see the PR" in place of a result, a reason or a question.
- The PR description keeps its own headings (`pr-workflow`); this shape is for the chat report.
- It says what each queue entry ended as, PRs waiting for the owner in queue order with their review
  steps and merge method, no merge command (`queue.md`, "The owner wait").
- One line per subagent run (agent, name, its `STATUS`, and what you checked after it: the `take`
  output and the diff you read), and the choice between yourself, one implementer and a split with its
  reason.
- One line with the recent status of `main`, read once at the end (`scripts/main-ci-status.sh
  --recent 5`: its summary line and any red or running run), under Done, or under Not verified when
  the read failed.
- One line with the full UI run on `main` (section 9: the output of `scripts/main-ui-run.sh --auto`, `NOT_DUE`
  with its reason or the result of the run), under Done, or under Not verified when it could not run.
- **The Workflow review ends every report, of a task and of an epic** (owner decision of 2026-12-14). It is short, under the heading
  `Workflow review`, with four labelled lines, each `none` when there is nothing to say:
  - `Bottlenecks:` what the work waited for most.
  - `Time lost:` how much and where, from a log or a script's output. A time that was not measured is called an estimate.
  - `Done badly:` what the workflow, its rules or its tools did badly, the agent's own mistakes included.
  - `Proposals:` what to change. A proposal that would make a check weaker is marked `weakens verification`.

  The review changes nothing by itself: a proposal is not a follow-up of `pr-workflow`, "Board", rule 1, and becomes a queue entry only
  after the owner says yes.
- The final report is sent only when the queue ends (`DONE` or the owner wait ran out) or after a
  stop-and-report condition, never between opening a PR and its Merge check; an interim line saying "continuing" is not
  a report and must be followed by the next tool call in the same turn.

## Never

- Push to `main`, force-push or amend, or cancel a CI run (the one exception: `scripts/cancel-head-ci.sh`, for
  the head that a decided fix of a failed job is about to replace).
- Enable GitHub's auto-merge setting (it stays off) or use `gh pr merge --auto`; change
  repository settings; edit a protected path outside the task.
- Read other credentials. The deny rules in `.claude/settings.json` are best effort, not a
  wall: don't try to get around them.
- Merge a PR for which one of section 8's conditions is not met, or an epic PR into `main`.
- Let a subagent push, open, review or merge a PR, run the gate, touch the queue or the review
  records, or integrate: only the orchestrator does (section "Subagents"; the subtask worker of an epic is an
  `implementer` too, `epic-orchestration`, "Roles"). Start a heavy run around `scripts/heavy-run.sh`.
- Do not join git commands that depend on each other with `;`. Join them with `&&`, so a failed
  command stops what follows (a failed `git revert` once let a following
  `git commit --amend` run). Run a history-changing command (`git revert`, `merge`,
  `cherry-pick`, `stash`) in its own tool call and read its output before the next command.
  The read-only review input block of `pr-review`, "Orchestrator's part", is not affected.
