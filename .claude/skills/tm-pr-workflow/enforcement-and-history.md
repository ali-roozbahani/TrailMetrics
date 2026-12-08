# Where enforcement and history differ from the rules

Read from `SKILL.md`, "Where enforcement and history differ from the rules". The rules are there; this file holds what the repo, CI and history actually do, as recorded.

- **Branch protection enforces CI and code owner review.** As read by the owner from the settings on 2026-11-30 (the
  machine token cannot read them): pull request required; approvals required: none; dismiss stale approvals: on;
  code-owner review: on; strict (up to date before merging): on; conversations, signed commits, linear history,
  deployments, lock branch: off; "Do not allow bypassing the above settings": off, so an administrator may bypass;
  force pushes and deletions: off. The required checks are `Repo tooling — policy checks and script self-tests` (the
  `tooling` job) and `Review — pr-reviewer`. So a PR that touches an owned path in `.github/CODEOWNERS` can't merge
  without the code owner's approval, a PR that touches no owned path needs no approval, and no PR merges with a red
  required check or while it's behind `main`, unless an administrator bypasses. #30–#37 were all merged with no review,
  before code owner review was required. The Android and iOS checks (`Android — all stages`, `iOS — all stages`) were
  required from before #38 until the owner removed them on 2026-11-30, when the build and test jobs moved to `main`.
- **The review check is required, but green is not approval.** `Review — pr-reviewer`
  (`.github/workflows/pr-review.yml`) is green for both `APPROVE` and `ESCALATE_TO_HUMAN`;
  the verdict is read from its annotation (`tm-agent-loop`, section 7, `merge.md`).
  The annotation holds the verdict and the count of `[important]` findings; the report is the workflow
  artifact `pr-review-report` of that run (kept 7 days), which the agent downloads with
  `gh run download` after `CHANGES`, blocking findings or a count above zero (`tm-agent-loop`,
  section 7).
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
  simulator, and for one that includes Android all Android UI tests on its dedicated AVD, and
  `scripts/main-ui-run.sh` runs both suites on `main` when it is due. CI's `android-build` job runs on Ubuntu,
  where the iOS simulator tests are skipped; they run in `ios-build`, `domain`'s and `data`'s since #34,
  `shared`'s since S3 of `protected-paths-review-2`. The `ios` job is the aggregator that carries the check
  name `iOS — all stages`: it runs no build step and is green only when `plan` and `ios-build` passed, or `ios-build`
  was skipped on a `light` or `android` decision (`android` accepts a skipped `android-build` on `light` or `ios`).
  Neither is a required check, so a skipped build job leaves branch protection nothing to wait for.
- **CI only runs on push for `main`.** `ci.yml`'s push trigger doesn't include `bugfix/**`, `chore/**`
  or `feature/**` (epic integration branches included), so those branches get CI only once the PR is open, and
  there only the tooling check and the CI reviewer, except an epic PR, which gets the full run (above). A full run of
  any other such branch is `workflow_dispatch`, started by hand (`gh workflow run CI --ref <branch>`). A dispatch run is read by the owner, not by `scripts/main-ci-status.sh` (which reads push runs only), and does not count for the agent's self-acknowledgement of a runner-not-acquired red run (`tm-pr-workflow`, "Before starting").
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
