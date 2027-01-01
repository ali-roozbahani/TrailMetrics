---
name: pr-workflow
description: Use for every task that will end in a commit, push or PR — creating the branch, running the Tier 1 local gate (scripts/pre-push-check.sh), the 2-attempt retry budget, commit message and PR title format, what the PR description must contain, Tier 2 (the automated test for each user-visible behavior, or a human check with its reason), and the standing boundaries (files not to touch as a side effect, no new dependencies, no module-boundary crossing, stating assumptions, following the task's reference pattern). Not for how to write the code itself (see the project's code skills, named in project-profile) or for planning multi-agent epics.
---

# PR workflow

This skill is the source of truth for the agent workflow (it replaced the retired
`docs/workflow/coding_agent_workflow.md` and the "Commit, branch & PR discipline" section of
`shared_conventions.md`). It records both the rules and what the repo, the gate script, the
push hook and recent PRs actually do. Where they differ, the repo wins for "what is
enforced", the rules here win for "what the agent should do". Multi-agent epics are covered
in `epic-orchestration`.

The task prompt only says *what* to do. Everything below applies to every task without the
prompt restating it, including committing, pushing and opening the PR: the agent does
those on its own initiative once Tier 1 passes.

What is true for this project only (its accounts, its modules, its gate's steps and tools, its coverage ratchets, its CI jobs and
GitHub settings, the reasons for a human check that name a tool or a device) is in `project-profile`; this skill points to the file
and heading where a rule needs such a fact. Where a sentence below and a sentence of `project-profile` say the same rule, they say it
with the same force: the one there names this project's tool or path.

## Requirements

- macOS for the local gate (the gate, the heavy-run lock and the hooks run on this Mac).
- GitHub as the host, with `gh` logged in as the bot account (`bot_login` in `config/workflow/project.json`), `jq` and `python3`.
- A default branch named `main`.
- The settings in `config/workflow/` that this skill's scripts read: `project.json` (the accounts, `workspace`, `state_dir`, the
  reviewer and worker agents, `required_checks`, `platforms`, `secret_files`, `open_skill_folders` and the lists the scripts need, such as
  `not_yet_tracked_patterns` and `classifier_checks`), `scope.json` (the classifier's
  rules) and `gate-steps.sh` (the gate's steps). Settings that cannot be read stop the gate, the hooks and the queue (fail closed).

## Topic files

Read each file when the task reaches its topic, not before; a reviewer reads it for a diff that touches the topic.
Section headings are unchanged, so a reference to `pr-workflow`, "<heading>", is found in this file or in the file
named here. The detail files that already existed (`gate-steps.md`, `gate-enforcement.md`, `tier2.md`, `board.md`,
`flake-log.md`, `pr-description-extras.md`, `test-counts.md`, `task-template.md`, `after-pr-open.md`,
`enforcement-and-history.md`) are named where this file points to them.

| File | Read it when |
|---|---|
| `commits-push-pr.md` ("Commits", "Push and PR", "PR description") | before the first commit of a task: the commit and PR title format, the push and PR commands, the headings of the PR description and the trailer |
| `retry-budget.md` ("Retry budget (2 fix attempts)") | the gate is red, or a fix of the gate is being made: what counts as an attempt, what does not, when to stop |
| `dependency-bump.md` ("Dependency version bump") | a dependency's version changes |


## Before starting

Every run starts with these steps, for a named task and a board pick alike (the commands as this project writes them, with its login
and clone: `project-profile`, "Before starting"):

```bash
gh api user --jq .login          # must print the bot account (bot_login in config/workflow/project.json)
cd <the clone>
git status --porcelain           # must be empty
git fetch --prune origin && git switch main && git pull --ff-only
scripts/prune-merged-branches.sh # deletes the local branches whose PR is merged
scripts/main-ci-status.sh --recent 5   # the last 5 push runs on main, newest first
scripts/main-ui-run.sh --status        # the last full UI run of main, and whether one is due
```

- Anything else (another login or clone, a dirty tree, a pull that can't fast-forward): stop
  and report.
- `scripts/prune-merged-branches.sh` deletes every local branch whose PR is `MERGED`, and every branch with no PR whose
  tip came to `origin/main` through a merge (`NO_PR-on-main`, with `git branch -d`, such as an epic's subtask branches;
  a new branch made from `main` with no commit of its own is kept), and keeps the rest; the `OPEN #n` and `NO_PR` lines it prints go in the report. A hook refuses to create a
  new branch until `scripts/prune-merged-branches.sh --check` exits 0 (exit 4 is unknown: report
  it, don't bypass). Whether GitHub deletes the remote branch itself is a repository setting
  (`project-profile`, `github.md`).
- `scripts/main-ui-run.sh --status` prints the last full UI run of every platform on `main` (its SHA, result and
  time) and `DUE <reason>` or `NOT_DUE <reason>`. `DUE` is reported first; with an empty queue run
  `scripts/main-ui-run.sh --auto` before the task (`agent-loop`, section 9), so a run that was due when the
  last session ended is not forgotten. It never fails the start of a task.
- `scripts/main-ci-status.sh --recent 5` prints, newest first, one line per run (run id, merge SHA,
  PR number or `-`, conclusion or `running`, `full`, `light` or `<platform id>-only` for a green run, failed job
  names) and `RECENT green=<n> light=<n> one-platform=<n> red=<n> running=<n> unverified=<n> unacknowledged-red=<n>`;
  its exit code is that of the newest run (0 green of any kind, 1 red, 3 running, 5 unverified, 4 unknown). It covers merges the agent did
  not make. Put the output first in the report.
  - A push run of `main` is classified like a pull request (owner decision of 2026-12-07): a merge whose files cannot
    affect any platform's build (docs, skills, tooling) gets a **light** run, which skips every build job.
    `success light` says nothing broke; it verifies nothing else. A merge whose files can affect one platform only
    (owner decision of 2026-12-08) gets a one-platform run, `success <platform id>-only`, which skips
    the other platform's build job. Wherever a rule below needs "a later green run of `main`", it means a full one
    (`success full`): a light or one-platform run does not verify a cancelled run and does not meet condition 3 of the
    self-acknowledgement. A flake count counts a run for a platform's job when that job ran and was green
    (`flake-log.md`).
  - `running`: skip it, say so in the report, go on. The next task looks again.
  - `unverified` (a line `cancelled unverified`, exit 5): the commit's push run was cancelled, so it is neither green nor red and
    nothing re-runs `main`. Report it with what verifies the commit instead: a green full UI run on that very commit
    (`scripts/main-ui-run.sh --status` prints the last one and its SHA) or the next full push run of `main` that is green, which tests
    a tree that holds it (a line `cancelled verified-by <run id>` says a later full green run exists; a light or one-platform run does not count). It is not a stop, and nothing is re-run on `main`;
    the owner decides whether to re-run it. Who cancelled it is not known from the run: do not assume a tool of this session did.
  - All `success` (of any kind): say nothing but the summary line.
  - An unacknowledged `failure`: STOP before any edit. Report the PR and merge SHA, the failed jobs,
    your classification from reading the log as data (`defect`, a flake already in `CI_FLAKES.md`,
    `infra` or `unknown`, with the evidence line) and your recommended way out; wait for the
    owner. Never fix or re-run anything on `main`. Where the platforms' build and test jobs run on a full push run of `main`, after
    the merge, and on no pull request but an epic PR (this project's CI: `project-profile`, `github.md`), a red build or test job is most
    likely a `defect` of the merged commit, and the way out is its fix or its revert as a PR (below). A full run of a branch, or again
    after the runner shortage, is the owner's `workflow_dispatch` (`gh workflow run CI --ref <branch>`). A dispatch run is read
    by the owner, not by `scripts/main-ci-status.sh` (which reads push runs only), and does not count for the agent's
    self-acknowledgement below.
  - The owner's "go on" after such a report is the trigger for
    `scripts/main-ci-status.sh --ack <run id>`, and, for a red run that is not the runner shortage, for the entry of
    its fix or revert, first in the queue: `scripts/queue/queue.sh add main-ci-red-<run id> --branch
    bugfix/main-ci-red-<run id> --first --kind agent --task <file>` (`agent-loop`, `queue.md`, "A red run of
    `main`"). `--ack` stores the highest acknowledged run id in `main-ci-ack` in the state folder (`state_dir` in
    `config/workflow/project.json`) and never lowers it. Runs at or below it are not unacknowledged: one
    `--ack` acknowledges every red run up to that id.
  - **The one case the agent acknowledges itself** (owner decision of 2026-11-30): a red run where all
    three hold, each read from GitHub as data:
    1. a failed job's check-run annotation says "The job was not acquired by Runner of type hosted";
    2. that job ran no step (its `steps` list is empty);
    3. a later full push run of `main` is green (`success full`; a light run built nothing, a one-platform run one
       platform), or the full UI run
       (`scripts/main-ui-run.sh --status`) is green, on a commit that contains the red run's commit (`git merge-base --is-ancestor <red sha>
       <green sha>`).

    Then the agent runs `--ack <run id>` without the owner, logs the run in `CI_FLAKES.md` as for any
    flake, and names the run and the three facts in the report. Because `--ack` acknowledges every run up
    to the id, this holds only when every unacknowledged red run at or below that id meets all three;
    any other red run, or one that meets only some of them, is a STOP for the owner as above. Why:
    the red push runs of #443 and #445 were only this flake, a later green run covered each commit, and
    the run still waited for the owner's "go on".
  A `MERGED-in-worktree` line of `prune-merged-branches.sh` also goes in the report, with its path;
  the owner removes the worktree.
- Create the task's branch from this local `main` (see "Branching").

- A task that belongs to a roadmap step (the owner named the step, or the task text or its board record names the step
  id): read that step in `docs/roadmap.md` first, its definition of done, `Design:` and `Board:` lines. A task with no
  step is not affected. Reading the roadmap never counts as the owner naming a step (`agent-loop`, section 1). When the
  step's `Board:` line and the board's records disagree, report it; the task does not edit `docs/roadmap.md` for it.
- Read the project's architecture overview, the README of every module the task touches and its learnings file
  (`project-profile`, "Before starting").
- Load the code skills for the modules touched (`project-profile`, "Skills") as well as this one.
- If the task names a board record, read `BOARD.md` first (see "Board").
- Task prompts follow the standard template in `task-template.md`. Treat the "should not
  change" part of `Scope` as a hard limit.

## Branching

- One feature or fix per branch.
- Create and check out the branch **before the first edit**. Never leave changes on the
  branch you started from, and never commit to `main`.
- Name: `<type>/<slug>`, where type is one of exactly three prefixes:
  - `feature/<slug>`: new functionality
  - `bugfix/<slug>`: fixing a defect
  - `chore/<slug>`: tooling, docs, config, CI, dependency bumps, refactors with no
    behavior change
- Use the name from the task's `Branch:` line. If it uses any other prefix (`docs/`, `ci/`,
  `fix/`, ...), switch to the closest allowed one and say so under "Assumptions" in the PR.
- Branch from the local `main` that "Before starting" left equal to `origin/main`, never from
  `origin/main` directly, unless the task names a different base or the branch is a queue entry
  built on its parent's local branch (`agent-loop`, section 9).
- Slug: lowercase, hyphenated, describes the change (`chore/fix-gate-test-coverage`,
  `bugfix/login-reset-profile-refetch`).

## Tier 1: the local gate (agent's job)

`scripts/pre-push-check.sh` must exit 0 before any push. The script is the description of the
gate: its header comment, the step file `config/workflow/gate-steps.sh`, its output (one line per step that ran, with the path of that
step's full log in the gate's log folder; a failed step also prints its failure block) and the `--self-test`
option of each `scripts/check-*.sh` script say what is checked, so read them rather than a list
here. Run the script itself, not a hand-picked command.

The steps, one bullet each, are in `gate-steps.md`; read it before the first gate run, and this project's steps in `project-profile`,
`gate.md`. Headlines: `scripts/classify-changes.sh` decides `light` or full, and a skipped step is not a pass (the PR's Tier 1 says which
steps ran and why the rest did not); a new script's `--self-test` goes on one of the two lists; the steps run cheapest first and a
failing step stops the gate, which is then fixed within the retry budget; `--static` runs only the cheap checks and is not a gate pass;
never pass a secret on a build tool's command line, and never read, print, create or commit a secrets file of the project; one heavy run
at a time, through `scripts/heavy-run.sh`; the coverage verification, the project's schema and floor checks and the shallow-clone check
are gate steps; the local reviewer's verdict for HEAD must be recorded before the full gate, which refuses to start without it, and
before every push, or the push hook refuses it (order `--static`, review, full gate: `agent-loop`, section 5).
A new or changed self-test case that compares two runs, or depends on time, order, random values or ids, is run 5 times before
every push that carries it, a later push of the branch included (`gate-steps.md`, "A new self-test case that can flake").

How it is enforced (the full text, with the exact shapes of the push and PR commands, is in `gate-enforcement.md`; read it before the first commit):

- The `PreToolUse` hook blocks the push and the PR creation unless `.git/.pre-push-check-passed` holds HEAD's SHA (the commit the gate checked): always **commit → `--static` → local review → run the gate → push**, and a new commit needs a fresh review and a fresh gate run. The one exception is an epic's integration branch, pushed as a draft PR while its final gate runs (`gate-enforcement.md`).
- The gate reads **committed** changes only. The hooks match on command text, so pass long text through a file (`git commit -F`, `--body-file`); the deny rules match the whole command text too (a command never names a secrets file of the project: `secret_files` in `config/workflow/project.json`, and the deny rules of `.claude/settings.json`).
- Run the gate as `scripts/pre-push-check.sh` alone; push the branch with an absolute `cd` or `git -C` when not in the clone; run `scripts/prune-merged-branches.sh` as its own command before creating a branch.
- A build tool's test task can run fewer tests than it seems to (this project's case: `project-profile`, `gate.md`); use the gate script and read counts as `test-counts.md` says.
- **Coverage ratchet.** A PR that adds tests to a module or package with a coverage floor raises that floor in the same PR, to the
  measured line coverage minus 1 to 2 points, rounded down. Verify it once: set it 1 point above the measured value, see the coverage
  verification fail for that module, restore. Never lower a floor to make a PR pass. If coverage barely moves because the remaining code
  needs infrastructure that isn't available, say so in the PR instead of padding tests. The floor check (gate and CI) fails when a floor
  is lower than on the base; lowering a floor is not supported by the mechanism: it needs a human PR that changes the script. This
  project's ratchets (the floor files, the commands that measure, the checks): `project-profile`, `gate.md`, "Coverage ratchet".
- A task is not done until Tier 1 has been run **and** its result reported in the PR.
- **A result is read from the check, not from what started it.** The result of a gate run is the line the gate itself prints
  last, and the record it writes for exactly the commit it checked. The exit code of a wrapper, a background task or a pipe
  around it is not the result, and a line a wrapper wrote is not the gate's. A step that acts on a green result (a merge, a push)
  names the commit it acts on and refuses without the record for exactly that commit. Why: a wrapper reports its own last
  command, so a red gate can look green. Example and mechanism: `LEARNINGS.md`, "The first epic run: a gate result read from a wrapper".

## Tier 2: what automated tests cannot show

The user-visible behavior of a change is validated by automated tests, not by a human on a device. A human check is listed only for one of three reasons: no automated test can observe it; a test seam or target that does not exist yet, tracked by a queued PR or a board record the PR names; the single final smoke check of a finished end-to-end feature. Each human check gives the behavior, the reason and the exact steps; a docs-, test-, CI- or skill-only change says plainly that nothing user-visible changes. The full text is in `tier2.md`; what no test can observe in this project is in `project-profile`, `tier2.md`.

## Boundaries

- Never change a protected path as a side effect of an unrelated task. Protected paths
  change only through their own explicitly scoped task and review. The single source of
  truth for which paths are protected is `.github/CODEOWNERS`; there is no list here.
  `scripts/check-protected-paths.sh` classifies a diff from it (`--files <path>...` for
  single paths). If a protected file is wrong and not of this task's subject (see "Docs
  follow the code you changed"), list it under "Follow-ups" instead and queue it as an owner
  entry ("Board", rule 1; #32, #33, #34 and #37 reported such files).
  The Markdown files of the reference skills (the folders of `open_skill_folders` in `config/workflow/project.json`) are not protected
  (their folders have ownerless lines in CODEOWNERS; `scripts/check-protected-paths.py` leaves a file there open when its name ends in
  `.md` and protects any other file there, a script, a binary or a settings file), so an agent may edit them in a task that calls for it;
  the reviewer judges that diff like any other, and the rule-change signal (`pr-review` item 10) escalates any removed or rewritten
  rule line.
- An agent never merges a PR that touches a protected path. The human merges those. The epic PR into
  `main` is always the human's; the subtasks of an epic are not PRs (`epic-orchestration`).
- **Docs follow the code you changed.** Before the final gate run, sweep: search the repo
  (code, skills, docs, comments, CODEOWNERS, scripts, CI, `BOARD.md` records) for the names,
  paths, slugs, counts and behaviours this task touches or makes stale, and check each hit.
  Fix in the same PR every hit of the task's own subject: a line now wrong because of the
  change, or the CI, gate or CODEOWNERS wiring of a script or file the change adds or
  changes. That is part of the task, not a side effect, so it needs no separate
  authorization, a protected path (a workflow file, which the agent pushes as a PR) included; the PR
  is then the human's to merge. The bound is 10 changed lines in 2 files per hit and 30
  lines for all hits. The authorization never covers changing a rule's content or
  strength, adding a rule or weakening a check. Drift about code this task didn't change,
  or a hit beyond the bound, is not fixed here: it goes where "Board", rule 1 says (a queued
  PR of its own, or a `BOARD.md` record) and is listed under "Drift found (not fixed)" in the
  PR description, with the line and what the code actually does.
  - A sentence that states what the code does today (a "today", "still", "not yet", "for now" or
    "currently" statement) holds none of the rule words, which `RULE_WORDS` in
    `scripts/check-skill-rule-changes.py` defines (the one list; its docstring names them). The rule
    it relates to is its own sentence next to it. Why:
    a line that mixes the two is listed by the rule-change signal (`scripts/check-skill-rule-changes.sh`)
    each time the statement is brought up to date, although no rule changed.
- **A new doc is reachable from a skill.** A PR that adds a file under `docs/` checks whether a skill (or
  `CLAUDE.md`) must link it, so that an agent working on the doc's topic finds it, and adds the link in the same PR
  where one is needed: the skill of the area the doc is about, in the place where that topic is. The PR description
  says the answer under "Doc links" (`pr-description-extras.md`): the link added, or why none is needed (an epic plan
  reached through its board record, an image, a record of a past decision no task acts on). Why: the owner must not
  have to notice a doc that no skill points to (owner decision of 2026-12-09; three release checklists had no link).
- **The workflow map follows the workflow.** A project can have a map of its workflow (this project's files and how to look at
  them: `project-profile`, "Workflow map"). A PR that changes how the workflow works updates the map in the same PR: a step, its
  order, who does it, where work goes back or stops, a limit the map names, or the file that holds a step's rule. This covers a change
  of a skill, a hook, the gate, CI, the queue or the merge conditions. The update is part of the task, not a side effect, and the
  bound of "Docs follow the code you changed" does not limit it. The PR description says the answer under "Workflow map"
  (`pr-description-extras.md`). Why: the owner decides from the map what to change in the workflow (owner decision of 2026-12-31).
- Never add a third-party dependency (of any package manager) unless the task's Scope names it. If the task can't be done without one,
  stop and say so (this project's precedent: `project-profile`, `history.md`).
- A third-party project's build wrapper, scripts, build files and plugins are code. Run or build them only in a
  scratch clone, and only after reading them.
- Never cross a module boundary that the project's code skills list (`project-profile`, `modules-and-epics.md`, "The module map and its boundaries"). If
  the task seems to need it, stop and report. Don't work around it.
- Never call a deprecated API (details per platform in the project's code skills).
- If the docs or conventions are ambiguous or silent on something the task needs, pick the
  most conservative reading and **state it** under "Assumptions". Never choose silently.
- Follow the structure, naming and pattern of the reference that the task's `Context`
  points to. The exception is a reference that hasn't been migrated to its target
  pattern yet. Then follow the target pattern and say so (this project's migrated patterns: `project-profile`, `modules-and-epics.md`, "The module map and its boundaries").

## Board

`BOARD.md` is the backlog of what the agent does not do on its own. The seven rules (0 picking work, 1 add, 2 delete, 3 report, 4 no board-only PRs, 5 epics, 6 leave other records alone) are in `board.md`; read it before touching `BOARD.md` or leaving anything for later. In short: a follow-up found while a task is done is a queue entry and a PR of its own, never a record, also when it needs the owner; a record only for an owner decision or design the owner opened, an epic, a sweep finding, a flake at count 3 or the records of a roadmap step; the PR that resolves a record deletes it in its own commit; every PR description carries a `Board:` line.

## Flake log

`CI_FLAKES.md` logs CI flakes and local UI flakes; the agent edits it. The rules (one entry per signature, local UI flakes, where the update goes, escalation at count 3, `fixed (unverified)` and `fixed`) are in `flake-log.md`; read it before logging a flake or fixing one.

## After the PR is open

The agent continues with `agent-loop`, sections 6 and 8 (`watching-ci.md`, `merge.md`), and posts the "Merge check" comment on
every PR. The human's part that follows, for context, is in `after-pr-open.md`.

Review comments turn into new commits on the same branch, each through the gate again.
Answer them in the PR (see #35's comment summarising its second commit) rather than
silently force-pushing.

## Where enforcement and history differ from the rules

What the repo, CI and history actually do where they differ from the rules above (branch
protection, CI's triggers and jobs, commit and branch history) is in
`enforcement-and-history.md` and, for this project's settings and jobs, `project-profile`, `github.md`. One decision stays here
because it is a rule for a future change:

- **A CI step that runs a build tool which can print the environment holds no secret unless it scrubs and filters.** The gate removes
  secret-looking variables (`scripts/scrub-env.sh`) and filters the build tool's dump of the environment out of its log; a CI step
  that does neither may hold no secret. If a secret is ever given to such a job, scrubbing and filtering become required first, with
  `set -o pipefail` in the step. This project's decision of 2026-10-18 about it, with its filter, is in `project-profile`, `gate.md`,
  "CI's build steps and the gate's scrubbing".
