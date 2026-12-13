# Tier 1: what the gate does, bullet by bullet

Moved word for word from `SKILL.md`, "Tier 1: the local gate" (the bullets from "`light` or full" to "Reviewer verdict"). The rules are unchanged; `SKILL.md` keeps their headline.

- **`light`, `test-only` or full.** `scripts/classify-changes.sh` decides. `light` means no changed file can
  affect the Android or iOS build or their tests: docs, skills and agent files, CODEOWNERS, the
  reviewer's workflow and the tooling scripts under `scripts/`, except the scripts on its
  `HEAVY_SCRIPTS` list (the ones a CI build or test step starts, the classifier, CI's helpers and the
  self-tests only the iOS job runs) and, for the gate only, its `GATE_ONLY_HEAVY_SCRIPTS` list (the gate,
  `heavy-run.sh`, `filter-xcode-log.sh`, `scrub-env.sh`: nothing in CI runs them, and their self-tests run in
  the always-run tooling job, so CI calls them light and the gate calls them full); a heavy script's reason is
  in the comment above its list. `scripts/check-heavy-scripts.sh` (a gate step, and run first by the CI classification)
  fails when a script that a build or test step runs is not on the list (and when a CI step runs a gate-only one): add it to `HEAVY_SCRIPTS`. On `light`
  the gate skips the Gradle build and test steps and the iOS steps; the checks that need
  no build, among them the Kover floors and Room schema checks, still run. A full run adds the
  iOS steps when the committed diff touches iOS or shared code, or when the gate cannot read the
  diff. A skipped step is not a pass: the PR's Tier 1 says which steps ran and why the rest did not.
  `test-only` (`scripts/classify-changes.sh --test-scope`: every changed file is a test source) runs the tests
  of that package or module, with SwiftLint, detekt, `koverVerify` and, for Kotlin tests, Android lint, and
  skips the production framework, the iOS build, `assembleDebug` and the UI suites. Its exceptions
  (`iosApp/Packages/TestSupport/**`, `shared-uitest/**`, `androidTest/**`, `androidApp/core-testing`) and the
  full gate for any other path or a mixed diff are in the classifier's header. An epic subtask is classified
  for `test-only`, for the UI scope and for the iOS steps from the integration tip it was brought up to (`subtask-merge.md`, step 6), and its narrowed
  pass writes no push marker.
- **Self-test of a new script.** Its `--self-test` goes on one of the two lists the gate and CI read
  (`scripts/checks/self-tests.sh` reads both): group `tooling` (CI's `tooling` job) on
  `scripts/checks/self-tests-tooling.list`, which `scripts/classify-changes.sh` treats as light, so
  a PR of tooling scripts and their registration stays light; an iOS group (CI's `ios-build` job) on
  `scripts/checks/self-tests.list`, a heavy file, when the script tests iOS-only things. Never into the
  Android build job; a job's name states what the job runs. `scripts/checks/self-tests.sh --check` fails
  on a script that has a self-test and is on neither list, and on another group in the tooling list.
- **The self-tests run in parallel.** The gate runs a group's script self-tests up to 8 at once
  (`TM_GATE_SELF_TEST_JOBS`, 1 for one after another), each with its own log, and prints one summary line per
  group. After a failure it starts no further self-test, waits for the running ones, prints the failure block
  of each one that failed and stops on the first failed in list order. The classifier's self-test once failed
  in a parallel run: a `cat <files> | grep -q` check under `pipefail` turned false when grep exited at its match
  and cat got SIGPIPE under load; its fixture runner now checks with `grep -Fq <text> <files>` (S6 of
  `docs/epics/gate-speed-and-live-activity-flake.md`).
- **A shallow clone.** The gate's first check, `scripts/check-full-clone.sh`, stops the gate before any
  step when the clone is shallow (CI's checkout is exempt); the fix is `git fetch --unshallow`. No
  script fetches at depth in a full clone: `scripts/check-board.py` and `scripts/ci/pr-base.sh` do it
  only when the checkout is already shallow, so setting CI's variables by hand is safe.
- **A failing step** (a timeout of a UI-test step counts) fails the gate and stops it: no later step
  runs, a failing script self-test included. The gate prints the step's failure block and `Gate stopped
  after "<step>". Fix it and run the gate again. Do not push.` Fix it within the "Retry budget"
  (`retry-budget.md`): a stop in the repo checks, self-tests or static checks is not a counted attempt, a
  stop in a test, build or later step is. A step after it did not run, so it is neither passed nor failed.
- **Order: cheapest first, across both platforms** (the header of `scripts/pre-push-check.sh` has the
  groups, its self-test the exact list): the repo checks and script self-tests, the static checks of both
  platforms (SwiftLint, Android lint, detekt), the unit tests of both, coverage verify and the builds, then
  the Android UI tests and the iOS UI tests. A step never runs before one it depends on. Before the long
  steps the gate stops on two problems of the machine: the missing iOS secrets config, and the dedicated
  UI-test emulator (`emulator-5560`) already attached (`scripts/check-ui-emulator-free.sh`; it never ends an
  emulator, the developer's own one does not trip it).
- **No UI suite on an epic subtask.** An epic subtask's gate (found as for `test-only`) runs no UI suite when its plan says
  `ui_risk: none` (`epic-orchestration`, `plan-format.md`, "UI-risky subtasks"). A marked subtask, a missing line or an unreadable plan
  runs the suites the UI scope names. It is a narrowed pass: no push marker. The integration branch and every ordinary branch are not affected.
- **iOS UI selection on an epic subtask.** When the iOS UI suite runs on an epic subtask's gate,
  `scripts/classify-changes.sh --ui-select` maps the changed paths to iOS UI-test classes: `iosApp/Packages/Route/**`
  the classes in `Route/`, `iosApp/Packages/Tracking/**` those in `Tracking/`, `iosApp/Packages/History/**` the two
  `Details*` classes, and `AccessibilityAuditUITests` and `LaunchUITests` in every selection. Any other path, and a
  diff that mixes a mapped and an unmapped path, runs the full suite; the Android suite is not narrowed. An ordinary
  branch and the integration branch run the full suite, and a narrowed pass writes no push marker.
- **`--static`.** `scripts/pre-push-check.sh --static` runs only the repo checks, the self-tests and the
  static checks, with the gate's commands, under the same lock, and stops at the first failure. It is
  not a gate pass: its last line is `STATIC_EXIT <n> HEAD <sha>`, and neither the
  push hook, `scripts/gate-result.sh` nor `scripts/epic/merge-subtask.sh` accepts it. A pass on a clean tree
  is noted in the git dir, and the full gate of exactly the same commit, base and scope in the same checkout then
  skips these checks and says so, with the time and the logs of that run (owner decision of 2026-12-12). It does so
  only when the log folder the note names ends that run with `STATIC_EXIT 0 HEAD <sha>` for the same commit (the last
  line of its `static-exit.log`, owner decision of 2026-12-13). Run
  `--static` right before the review and change nothing in between, or the full gate runs them again. Tier 1 says
  that they ran in `--static`. An `implementer`
  may run it, through `scripts/heavy-run.sh`, and nothing else of the gate.
- **Secrets.** Never pass a secret (the Maps key among them) on an `xcodebuild` command line:
  `xcodebuild` echoes its arguments, and the gate's log filter hides only Xcode's
  exported-environment lines. The iOS secrets config (README "iOS", step 2) is git-ignored; when
  the gate stops because it is missing, never read, print, create or commit it: stop and
  report.
- **One heavy run at a time.** The gate starts itself under `scripts/heavy-run.sh`, the
  machine-wide lock for Gradle and xcodebuild runs: when another heavy run is going, the gate
  prints who it waits for and starts when that run ends. Any other Gradle or `xcodebuild` command
  the agent starts goes through `scripts/heavy-run.sh <command>` too (two at once took twice as
  long each and pushed swap up on this Mac). A wait is not a failure and not an attempt.
- **Coverage.** `koverVerify` fails the gate when a module is below its minimum in
  `config/kover-floors.properties`; see "Coverage ratchet". A module with no floor gets one when
  its first test of its own runs on the Android host. The iOS package tests run with coverage, and
  "iOS package coverage" (`scripts/check-ios-coverage.sh --results`) fails the gate when a package's
  logic coverage is below its floor in `config/ios-package-coverage-floors.properties`; "ios coverage floors"
  (`--base`) runs in every classification, like the Kover floors check.
- **Room schema.** `scripts/check-room-schema.sh --base <merge-base>` runs in every
  classification: schema files under `data/schemas/` are append-only, a version bump needs its
  schema file, `MIGRATION_M_N` and a test naming it, and `data/src/*Main/` has no
  `fallbackToDestructiveMigration`. The build must leave `data/schemas/` unchanged (a modified,
  deleted or untracked file there fails the gate).
- **Reviewer verdict.** Every push needs the local `pr-reviewer` verdict for HEAD recorded
  first, `light` or full, docs-only or not. The full gate refuses
  to start without it (see the end of this bullet) and prints it again at its end, and the push hook refuses a push (exit 2) unless the record is
  `APPROVE` or `ESCALATE_TO_HUMAN` for HEAD; "no review verdict recorded" means you have not
  run it: go back. A second hook, `scripts/claude-hooks/require-local-review.sh`, also blocks
  `git push` and `gh pr create` unless the reviewer's own report for the commit that would be
  pushed (the pushed ref resolved to a SHA: `git push origin other:branch` needs the review of
  `other`) allows it; "Push and PR" (`commits-push-pr.md`) says how to satisfy it. The same hook blocks
  a push or PR of a queue entry's branch that `scripts/queue/queue.sh may-push` refuses (`tm-agent-loop`,
  `queue.md`, "The push hook"). A terminal push by the human is not seen by the hook, unchanged. When to run it and record it (after the last commit and `--static`, before the full gate, again after
  every new commit) is in `tm-pr-review`, "Orchestrator's part". The full gate itself refuses to start without an
  `APPROVE` or `ESCALATE_TO_HUMAN` verdict for HEAD; the order and its reason are in `tm-agent-loop`, section 5.
