# Plan: faster epic runs, and three rules for how the agent works

- **Slug:** workflow-speed-and-rules
- **Integration branch:** none. A chain of plain PRs against `main`, one per entry, in the order below. Most touch a protected
  path, so the owner merges them.
- **Goal:** an epic like `theme-tokens` takes less time, and nothing that is checked before its merge today goes unchecked.
- **Out of scope:** iOS UI selection for ordinary PRs and two iOS simulators at once (the owner declined both on 2026-12-12); a third
  worker; Android and iOS UI suites at the same time; any change to `.github/workflows/`; product code.
- **Approved by:** the owner's merge of the PR that adds this plan. Until then none of W1 to W9 is built.
- **Status:** proposed
- **Source:** the owner's answers of 2026-12-12 to the report on the `theme-tokens` run.

Numbers: **L** read from the logs of the `theme-tokens` run, **D** derived from them, not timed on their own.

## The entries, in order

| # | Queue entry | What changes | Expected saving |
|---|---|---|---|
| W1 | `subtask-gates-without-ui-suites` | a subtask's gate skips both UI suites, unless the plan marks it UI-risky | 109 min in `theme-tokens` (D) |
| W2 | `ui-scope-floors-and-epic-base` | floor files count for no platform; a subtask's scope is read from the epic's tip | about 4 min on top of W1 (D), more for UI-risky subtasks |
| W3 | `gate-reuses-static-pass` | the gate does not repeat `--static` for the same commit | about 10 min per epic (D) |
| W4 | `epic-final-gate-and-ci-together` | the epic branch is pushed as a draft PR while its final gate runs | up to 23 min per epic (D) |
| W5 | `cold-start-compare-script` | one script runs the cold-start comparison by the documented method | 62 min in `theme-tokens` (D) |
| W6 | `performance-checks-by-trigger` | a measurement when the diff touches what it measures, and before a release | none; it adds protection |
| W7 | `epic-plan-template-allowed-paths` | the plan template states the two allowed path forms | avoids a stop at the start |
| W8 | `orchestrator-stays-in-main-clone` | the orchestrator never enters a worker's worktree | avoids a stop (10 min, L) |
| W9 | `reviewer-notes-are-judged` | every reviewer note gets a line saying what was done with it | none; it makes reports complete |

W1 to W4 change the same files, so each is built on the one before. W6 uses W5's script. W7 to W9 depend on nothing and can move up.

## W1. Subtask gates without the UI suites

**Decision (owner, 2026-12-12).** A subtask's gate runs everything except the two UI suites. The epic's final gate runs both. A plan may
mark a subtask as UI-risky; that subtask's gate also runs its UI tests.

**How it works**

- The plan's subtask block gets `ui_risk: none` or `ui_risk: <reason>`. `plan-format.md` says when to use a reason: app start, the root
  view or navigation, permissions, notifications, the Live Activity, or a screen that a later subtask builds on.
- The gate recognises a subtask as it does today (`gate_epic_subtask_tip`) and reads the mark from `docs/epics/<slug>.md` on the branch, by
  the subtask's `branch:`. Nobody has to remember a flag.
- **Fail safe:** no plan file, no matching block, no `ui_risk` line or an unreadable one means the UI tests run.
- A UI-risky subtask runs the suites its UI scope names (W2); the existing iOS selection still applies to it.
- A pass without UI suites is a narrowed pass, as today's test-only pass is: recorded for `merge-subtask.sh`, no push marker. The gate
  prints that the suites were skipped and why, so it does not read as a UI pass.
- The combination of a `gate_with` pair runs the UI tests when either half is marked.
- A worker that adds or changes a UI test runs that class before it hands over, and says so in its report. The gate does not repeat it.

**What is lost.** A break that only a UI test finds appears at the final gate, after later subtasks were built on it. In the three epics
with a kept log that was 1 of 26 subtask gate runs (L). It costs a diagnosis, a fix and one more final gate.

**Files:** `scripts/pre-push-check.sh`, `plan-format.md`, `subtask-merge.md`, `spawning-subtasks.md`, `running-an-epic.md`, `gate-steps.md`,
`CLAUDE.md`.

**Done when:** gate self-test cases cover an unmarked, a marked and an unreadable subtask, a pair with one marked half, the integration
branch and an ordinary branch; the last two still run every suite their scope names.

## W2. The UI scope: floor files and the epic's base

**Decision (owner, 2026-12-12).** Floor files do not count as both platforms, and the scope compares with the epic's base, not `main`.

**Why.** Each platform subtask also raised a floor in `config/`, which counts as both platforms today. From the third subtask on, the diff
against `main` also held its siblings' files. Fixing only one of the two would not have helped most of them.

**How it works**

- `classify-changes.sh --ui-scope`: `config/kover-floors.properties` and `config/ios-package-coverage-floors.properties` are `none`. They are
  still `full` for the gate, so unit tests and coverage run. CI's platform decision does not change.
- For an epic subtask the gate reads the UI scope from the integration tip, the base that the test-only class already uses. Ordinary
  branches and the integration branch keep the merge-base with `origin/main`.
- The decision whether the iOS build steps run uses the same base (**O1**).

**Files:** `scripts/classify-changes.sh` and its fixtures, `scripts/pre-push-check.sh`, `gate-steps.md`.

**Done when:** fixtures cover each floor file alone, with Android files and with iOS files; a self-test shows that a sibling's merged iOS
file does not make an Android subtask run the iOS UI suite.

## W3. The gate does not repeat `--static`

**How it works**

- A passed `--static` writes one record in the checkout's git dir: the commit, the base, the decision and scope, and the time.
- It is written only when the working tree was clean at the start and at the end and HEAD did not move.
- The full gate skips the repo checks, the self-tests and the static checks only when commit, base, decision and scope all match. Otherwise
  it runs them. It prints the skip with the time and the log path of the run it relies on.
- A worker's `--static` does not count: its worktree has its own git dir.
- The removal of Room's stale schema output, which sits among the static checks today, still happens in every gate.
- The record never allows a push by itself. It is only one of W4's conditions.

**What is lost.** Nothing for the same commit. A tool changed on the machine in the minutes between the two runs would go unnoticed until CI.

**Files:** `scripts/pre-push-check.sh`, `gate-steps.md`, `tm-agent-loop/SKILL.md` section 5, `CLAUDE.md`.

**Done when:** self-test cases cover a match, another commit, another base, another scope, a dirty tree, and a missing or malformed record.

## W4. The final gate and CI at the same time

**Scope.** Only the epic PR. An ordinary PR's CI takes about 3 minutes, so it gains little.

**The normal case**

1. `--static` and the whole-branch review pass on the final commit, as today.
2. The final gate starts in the background. It writes a "running" record (commit, process id) and removes it when it ends.
3. The branch is pushed and the PR opened **as a draft**. Its Tier 1 says that the gate is running, and on which commit.
4. The gate and CI run side by side.
5. When the gate is green, the description gets its final text with the gate's `GATE_EXIT 0` line, and the PR leaves draft.
6. The Merge check follows when CI is green too.

**The push hook** allows a push without the pass marker only when all of these hold:

- the branch is `feature/epic/<slug>`;
- the review of exactly this commit allows it;
- the static record of W3 is for exactly this commit;
- a live, full gate run is on exactly this commit.

Opening the PR in that state needs `--draft`. The hook also blocks taking the PR out of draft until the gate has passed on that commit.
Every other branch keeps today's rule.

**Why a draft.** GitHub does not merge a draft, so an epic PR whose gate is running or red cannot be merged by accident.

**When the gate is red**

| Case | What happens |
|---|---|
| A real defect | The PR stays a draft. The agent reads the gate's failure and what CI has found so far, and fixes both in one commit. Once the fix is decided, `scripts/cancel-head-ci.sh` stops the old CI run. Then `--static`, the review, a new gate and the push. It counts as one of the gate's 2 fix attempts. |
| A known UI flake | The gate runs again on the same commit. Nothing is pushed, and CI's result stands. The flake is logged. |
| The environment (an emulator in use, a killed run) | The same as a flake, and not a fix attempt. |
| CI is red while the gate still runs | The gate finishes first, so one fix covers both. It counts as a CI-fix round. |
| The fix attempts are used up | The run stops. The PR stays a draft, its description names the failing step, and the report says so. |
| The session ends during the gate | The running record is dead, so the hook allows nothing. The next session finds a draft PR with no passed gate and runs the gate again. |

**What it costs.** A red gate wastes a CI run. The repository is public and uses GitHub's standard runners, so that costs no money. Locally
it takes as long as today.

**Files:** `scripts/pre-push-check.sh`, `scripts/claude-hooks/block-git-push.sh` and its fixtures, `running-an-epic.md`,
`merging-the-epic.md`, `gate-enforcement.md`, `CLAUDE.md`.

**Done when:** hook self-test cases cover each condition missing on its own, a dead process id, another branch, a PR opened without
`--draft`, and leaving draft before the pass. The next epic reports the real saving.

## W5. One script for the cold-start comparison

**Why.** In `theme-tokens` three Android runs broke the documented method and two iOS setups failed: 62 minutes (L).

**How it works**

- `scripts/perf/cold-start-compare.sh --before <commit> --after <commit> --platform android|ios` makes its own two worktrees, builds both
  sides first, measures, prints the result and removes the worktrees. It runs under the heavy-run lock.
- **Android:** a fresh, wiped emulator for every series, and the 180 s wait. **iOS:** the settled-simulator check before every series, and
  both the first frame and the first screen, because the first frame may be an empty one.
- Four series per side in the order B A A B A B B A (B before, A after), 20 launches each.
- **The rule, fixed before the run:** slower means a pooled median more than 5% higher and slower in at least 3 of 4 pairs. It prints
  `SLOWER`, `NOT_SLOWER` or `NO_RESULT` (a failed series), with every median.
- It takes about 39 min on Android and 30 min on iOS (L).

**Files:** the new script with a self-test against fake tools, `scripts/README.md`, the self-test list, both cold-start docs. The queue entry
`cold-start-docs-what-the-first-frame-shows` goes first, so the docs say why.

**Done when:** the self-test covers the order, a failed series and each result; one real run per platform of a commit against itself prints
`NOT_SLOWER`.

## W6. Performance checks by trigger and before a release

**Trigger.** `scripts/perf/measure-scope.sh --base <ref>` reads the diff and prints which measurement it calls for, or `none`:

| Measurement | What triggers it |
|---|---|
| Cold start, Android | the Application class, `MainActivity`, the app's navigation root, the manifest, R8 and build-type settings |
| Cold start, iOS | the app target's entry point and root view, the Xcode build settings |
| Cold start, both | the Koin start in `shared`, the theme's root, the Route screen's first load, a version bump of a library the app starts with |
| First map frame | the Route map's files on that platform |

- The agent runs it once per PR, and once per epic after the last subtask and before the final review. The PR description gives the result,
  or the line `none`.
- `SLOWER` is a stop for the owner, with the numbers.
- The gate only prints the line. It never fails on it and never measures.

**Before a release.** Both release docs get a step: cold start and first map frame on the release commit, compared with the baselines in
`docs/performance/README.md` under its existing 10% budget. A regression over the budget is the owner's decision before the upload. The
two-hour tracking runs are not part of it.

**Files:** the new script with fixtures, `scripts/README.md`, the self-test list, `scripts/pre-push-check.sh` (the printed line),
`docs/performance/README.md`, `tm-robustness/performance.md`, `docs/release/android-release-build.md`, `docs/release/ios-release-build.md`,
`tm-agent-loop/SKILL.md`, `running-an-epic.md`.

**Done when:** fixtures cover each row of the table and a diff that triggers nothing, and both release docs have the step.

## W7 to W9. The three rules

Their full texts are the queue entries; the owner decided them during the `theme-tokens` run.

- **W7.** An `allowed_paths` entry is a file path or a directory as `dir/**`, nothing else. The template, the worked example and the
  conventions in `SKILL.md` all say so. Reason: the start check and `worktree.sh` accept no other form, and two epics stopped on it.
- **W8.** The orchestrator never changes its directory into a worker's worktree. The one exception to staying in the main clone is entering
  the review tree to start the reviewer, with the return as the next tool call of its own. If it happened anyway: return first.
- **W9.** Each reviewer note that is not a plain fact gets one line, `note: fixed in <sha>` or `note: skipped, <reason>`, in the PR and in
  the terminal report. Only a real and cheap defect is fixed. The report stands alone, because the owner often forwards only that.

## Rule lines that change

| Where | Today | After |
|---|---|---|
| `CLAUDE.md`, the gate rule | on an epic subtask, the iOS classes its changed feature maps to | on an epic subtask no UI suite, unless its plan marks it `ui_risk` (W1) |
| `running-an-epic.md`, step 4.5 | the push needs the review and the gate marker; "The PR is not a draft." | pushed as a draft while the final gate runs; leaves draft when the gate passes (W4) |
| `spawning-subtasks.md`, "Isolation" | "Every subtask runs the full gate." | every subtask runs the gate without the UI suites (W1) |
| `tm-agent-loop`, section 4 | notes never trigger another round | unchanged, and each judged note gets its line (W9) |

Each PR quotes the exact old and new wording, and what `scripts/check-skill-rule-changes.sh` prints for it.

## What does not change

- The epic's final gate runs everything, both UI suites included, on the exact commit that is merged.
- Ordinary PRs run the gate they run today, apart from W3's skip and W2's floor files.
- The full UI run on `main`, CI's jobs, the coverage floors, the review before every gate, and who merges.

## Open points

- **O1.** Should W2 also read the iOS build steps' scope from the epic's tip? Recommended: yes. Otherwise every Android subtask after the
  first iOS one still builds iOS. The final gate builds both. Merging this plan without a comment accepts it.
