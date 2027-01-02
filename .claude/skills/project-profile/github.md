# This project on GitHub: required checks, build jobs, settings, CI

Read from `pr-workflow`, `enforcement-and-history.md`, `agent-loop`, `merge.md` and `watching-ci.md`, and `epic-orchestration`,
"Protection". The rules are there, in neutral words; this file holds this project's names and settings. The required checks, the build
jobs and the platforms are data in `config/workflow/project.json` (`required_checks`, `platforms` with `ci_build_job`); the sentences
below name them because they say something about them.

## Branch protection, CI and history, as recorded

Word for word from `pr-workflow`, `enforcement-and-history.md`, as it was before the method was made neutral.

- **Branch protection enforces CI and code owner review.** As read by the owner from the settings on 2026-11-30 (the
  machine token cannot read them): pull request required; approvals required: none; dismiss stale approvals: on;
  code-owner review: on; strict (up to date before merging): on; conversations, signed commits, linear history,
  deployments, lock branch: off; "Do not allow bypassing the above settings": off, so an administrator may bypass;
  force pushes and deletions: off. The required check is `Repo tooling — policy checks and script self-tests` (the
  `tooling` job); the review check of CI, also required then, went with its workflow on 2026-12-09 (owner decision).
  So a PR that touches an owned path in `.github/CODEOWNERS` can't merge
  without the code owner's approval, a PR that touches no owned path needs no approval, and no PR merges with a red
  required check or while it's behind `main`, unless an administrator bypasses. #30–#37 were all merged with no review,
  before code owner review was required. The Android and iOS checks (`Android — all stages`, `iOS — all stages`) were
  required from before #38 until the owner removed them on 2026-11-30, when the build and test jobs moved to `main`.
- **The protected-paths check runs in the gate and in CI** (the "Protected paths check"
  step of CI's `tooling` job).
- **"Automatically delete head branches" is enabled.** GitHub deletes a PR's remote branch
  when it merges; the local branch is the agent's to delete ("Before starting").
- **The gate is a Claude Code hook, not a git hook.** It is a `PreToolUse` hook, so it
  only gates pushes made from a Claude Code session. A push from a terminal skips it.
- **CI doesn't mirror the gate exactly.** CI's Android and iOS build and test jobs run on a push of `main` (after the
  merge), on `workflow_dispatch` and on an epic PR (head `feature/epic/**` of this repository), never on another pull
  request (owner decisions of 2026-11-30 and 2026-12-03). On `workflow_dispatch` and an epic PR they run in full, whatever the diff;
  a push of `main` is classified from its own diff like a pull request (owner decision of 2026-12-07,
  `scripts/classify-changes.sh --github`), so a light push (docs, skills, tooling) skips them, a push whose files can
  affect one platform only runs that platform's job alone (owner decision of 2026-12-08, the classifier's "CI
  platform"), and an unsure one (a force push, no usable before commit) is full. Unlike the gate, CI's iOS job has
  no iOS path filter: `ios-build` ("iOS build — lint, app build, package tests") runs SwiftLint, the iOS build, the
  test-only framework variant build with its API check and the iOS simulator and package tests on every full or
  ios-only push of `main`, while the gate skips its iOS steps for a diff with no iOS or shared file. So an iOS problem that such a diff
  causes, or one already on `main`, is first seen in `main`'s push run. The UI tests of both platforms are not run in
  CI (the two iOS UI jobs, `ios-build-ui` and `ios-ui`, left CI in the cleanup of the owner's step 5:
  `git log -S ios-build-ui -- .github/workflows/ci.yml` finds the commit): for a diff whose UI scope
  (`scripts/classify-changes.sh --ui-scope`) includes iOS the gate runs ALL iOS UI tests on its pinned
  simulator, and for one that includes Android all Android UI tests on its dedicated AVD (a few basic tests on both for a diff of only
  gate scripts, tooling and settings, `gate.md`), and
  `scripts/main-ui-run.sh` runs both suites on `main` when it is due (not one that a merged PR's gate passed when only files of `config/main-ui-reuse-paths.txt` changed since). CI's `android-build` job runs on Ubuntu,
  where the iOS simulator tests are skipped; they run in `ios-build`, `domain`'s and `data`'s since #34,
  `shared`'s since S3 of `protected-paths-review-2`. The `ios` job is the aggregator that carries the check
  name `iOS — all stages`: it runs no build step and is green only when `plan` and `ios-build` passed, or `ios-build`
  was skipped on a `light` or `android` decision (`android` accepts a skipped `android-build` on `light` or `ios`).
  Neither is a required check, so a skipped build job leaves branch protection nothing to wait for.
- **CI only runs on push for `main`.** `ci.yml`'s push trigger doesn't include `bugfix/**`, `chore/**`
  or `feature/**` (epic integration branches included), so those branches get CI only once the PR is open, and
  there only the tooling check, except an epic PR, which gets the full run (above). A full run of
  any other such branch is `workflow_dispatch`, started by hand (`gh workflow run CI --ref <branch>`). A dispatch run is read by the owner, not by `scripts/main-ci-status.sh` (which reads push runs only), and does not count for the agent's self-acknowledgement of a runner-not-acquired red run (`pr-workflow`, "Before starting").
- **Commit types have been used inconsistently.** The retired docs listed only
  `feat`/`fix`/`refactor`/`build`/`docs`/`test`. `chore` is the most-used type since #30,
  and the same kind of change has been typed differently (`chore(ci)` in #33,
  `build(ci)` in #34).
- **The PR description checklist is only partly followed.** #32, #34 and #35 have all four
  items. #33, #36 and #37 have no "Skills/docs followed" and no Tier 2 line, and #30/#31
  follow neither. This skill makes all four headings mandatory.
- **Branch prefixes were looser before #30.** `docs/` (#10, #27), `ci/` (#5) and `phase-*`
  (#1, #2) branches exist in history. Since #30 every branch is `feature/`, `bugfix/` or
  `chore/`.
- **Three commits reached `main` without a PR** (`0add288`, `0ff3ccc`, `6c37a62`, all on
  2026-09-19). That was before #30 turned on the current protection. Every change since
  has gone through a PR.
- **The Boundaries list is wider than `CLAUDE.md`'s.** `CLAUDE.md` lists
  `docs/architecture`, CI, lint config and itself. It doesn't list the gate script, the
  hook, `.claude/settings.json` or the skills. This skill adds those (assumption: they're
  as load-bearing as CI config).
- **The retry budget was never defined precisely.** The retired workflow doc said
  "2 fix attempts" without defining an attempt or saying whether review rounds and
  follow-up PRs count. The definition above is this skill's reading. GitHub doesn't record
  local gate failures, so recent PRs can't show how often the budget is actually hit.

From `pr-workflow`, "Before starting":

- `scripts/prune-merged-branches.sh` deletes every local branch whose PR is `MERGED`, and every branch with no PR whose
  tip came to `origin/main` through a merge (`NO_PR-on-main`, with `git branch -d`, such as an epic's subtask branches;
  a new branch made from `main` with no commit of its own is kept), and keeps the rest; the `OPEN #n` and `NO_PR` lines it prints go in the report. GitHub deletes the remote branch itself ("Automatically delete head
  branches" is on).
- An unacknowledged `failure` of a push run of `main`: the Android and iOS jobs run on a full push run of `main`, after
  the merge, and on no pull request but an epic PR (owner decisions of 2026-11-30 and 2026-12-03), so a red build or test job is most likely a `defect` of the merged
  commit, and the way out is its fix or its revert as a PR (below).
- A push run of `main` is classified like a pull request (owner decision of 2026-12-07): a merge whose files cannot
  affect the Android or iOS build (docs, skills, tooling) gets a **light** run, which skips both build jobs.
- `scripts/main-ui-run.sh --status` prints the last full UI run of both platforms on `main` (its SHA, result and
  time) and `DUE <reason>` or `NOT_DUE <reason>`.

- `scripts/main-ci-status.sh --recent 5` prints, newest first, one line per run (run id, merge SHA,
  PR number or `-`, conclusion or `running`, `full`, `light`, `android-only` or `ios-only` for a green run, failed job
  names) and `RECENT green=<n> light=<n> one-platform=<n> red=<n> running=<n> unverified=<n> unacknowledged-red=<n>`;
  its exit code is that of the newest run (0 green of any kind, 1 red, 3 running, 5 unverified, 4 unknown).

## The required check, the build jobs and what runs on a pull request

- The required check is `Repo tooling — policy checks and script self-tests` (the `tooling` job, about 3 minutes). The build jobs are
  `Android build — lint, Detekt, tests, coverage, debug build, Room export` and `iOS build — lint, app build, package tests`, with the
  aggregator checks `Android — all stages` and `iOS — all stages`; an epic PR's CI takes 15 to 40 minutes in all.
- The macOS jobs' runner-not-acquired flakes are the entry `ios-2a-job-not-acquired` of `CI_FLAKES.md`.
- The base-compared steps of ci.yml that call `scripts/ci/pr-base.sh` besides the classifier are, as its header said before S9b of
  `docs/epics/neutral-workflow.md`, word for word: 'the "Kover floors check" and "Room schema check" steps of .github/workflows/ci.yml'.
  The same S9b took this project's names out of the method's headers: `scripts/check-full-clone.sh` named the Room schema check among
  the diff checks, and `scripts/check-ci-triggers.py` gave as the cost of a second run "the macOS iOS job".
- GitHub's Automatic Dependency Submission runs its job `submit-gradle` on every branch push of this repository;
  `scripts/wait-for-checks.sh` drops it by its workflow's `dynamic/` path (its header named the job before S9b).

Word for word from `agent-loop`, `merge.md` and `watching-ci.md` and `queue.md`:

1. The required CI check is green on the head SHA: `Repo tooling — policy checks and script self-tests` (name
   exactly). The Android and iOS builds do not
   run on a pull request other than an epic PR, which the agent never merges (ci.yml, owner decisions of 2026-11-30
   and 2026-12-03); their proof before the merge is condition 6, and `main`'s push run is their first CI run when it is full (a light
   push run, for a diff no build can depend on, skips them, and a one-platform push run skips the other platform's).
3. The author is `peter-christofer-bot`.

```bash
gh api "repos/{owner}/{repo}/commits/$SHA/check-runs?filter=latest" \
  --jq '.check_runs[] | select(.name == "Repo tooling — policy checks and script self-tests") | [.name, .status, .conclusion] | @tsv'
```

**What runs on a pull request.** The tooling job (`Repo tooling — policy checks and script self-tests`, about
3 minutes). ci.yml's Android and iOS jobs do not run on a pull
request and show as skipped (owner decision of 2026-11-30): they run on the push of `main` after the merge when that
push is full (a light push skips them, as its files cannot affect either build, and an android-only or ios-only push
skips the other platform's job), and the
local gate on the exact head is their check before it (`merge.md`, condition 6). The exception is an epic PR (head
`feature/epic/**` of this repository; owner decision of 2026-12-03): it gets the CI of a full push of `main`, `plan`
(decision `full`, whatever the diff), the Android and iOS build jobs and the checks `Android — all stages` and `iOS — all stages`, 15 to
40 minutes in all (`epic-orchestration`, `merging-the-epic.md`, condition 3).

- **A job not acquired by a runner on an epic PR.** A macOS job of an epic PR that fails with "The job was not acquired
  by Runner of type hosted" (it ran no step) is class (c).
- Never GitHub's branch update: the head it makes has no local gate, so merge
  condition 6 is "no" for
  it, and the Android and iOS builds do not run on a queue PR (owner decision of 2026-11-30; only an epic PR gets them).
- A full push run of `main` is the
  first CI build of the Android and iOS code (they do not run on a queue PR), so a red run there is a
  regression or the runner shortage; a light push run (a merge of docs, skills or tooling) builds neither, a
  one-platform run (`android-only`, `ios-only`) builds one, and neither verifies anything older (`pr-workflow`, "Before starting").

## The epic branches

Word for word from `epic-orchestration`, "Protection", "Naming" and `epic-branch-protection.md`, and `merging-the-epic.md`:

- The integration branch is local until the
  epic PR is opened, and `main`'s own protection guards the epic PR. As the owner read it from the settings on 2026-11-30: pull request
  required; approvals required: none; dismiss stale approvals: on; code-owner review: on; strict (up to date before merging): on; conversations,
  signed commits, linear history, deployments, lock branch: off; "Do not allow bypassing the above settings": off, so an administrator may
  bypass; force pushes and deletions: off; required check `Repo tooling — policy checks and script self-tests`.
  The Android and iOS builds run on the epic PR but are not required checks of `main`'s protection; merge condition 3
  (`merging-the-epic.md`) requires them green.
- The epic PR gets the full CI run of a
  full push of `main`, the Android and iOS jobs included, whatever its diff (a push of `main` itself can be light or one-platform) (owner decision of 2026-12-03).
- (The earlier ruleset had also been created with an Android check name that no longer existed, `Android — Lint, Detekt, Tests, Build`, and without the tooling check: a required name that no
  job has blocks every PR for good. That risk is gone with the ruleset.
- CI is green on the epic PR's current head for every check, `Android — all stages` and `iOS — all stages` included (`agent-loop`, section 6).
- **After merge**: GitHub deletes the remote epic branch on merge ("Automatically delete head branches" is on).

From `pr-workflow`, `flake-log.md`:

- The owner decides on pinning the runner label when the count shows a pattern (the entry `ios-2a-job-not-acquired` of
  `CI_FLAKES.md` is the one for the macOS jobs).
- Logging it is the CI flake rule with these differences: the **job** is `local gate: <Android|iOS> UI tests`
  or `local main run: <Android|iOS> UI tests` (the run where it failed).
- A run counts for the job of a platform when that job ran and was green: a `success full` run, and the
  one-platform run of that platform (`success android-only` for an Android job, `success ios-only` for the iOS job;
  owner decision of 2026-12-08).
