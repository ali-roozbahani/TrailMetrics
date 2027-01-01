# This project's gate: its steps, its ratchets, its tool rules

Read from `pr-workflow`, "Tier 1: the local gate" and `gate-steps.md`. The method (the classes, the order of the groups, the stop at
the first failure, `--static`, the record) is there, in neutral words; this file holds what this project's gate runs and the rules that
name its tools. The steps themselves are the functions of `config/workflow/gate-steps.sh` (one per group, the reasons in its comments);
the engine that runs them is `scripts/pre-push-check.sh`. This file says the same in words.

## The headline, as this project says it

The steps, one bullet each, are in `gate-steps.md`; read it before the first gate run. Headlines: `scripts/classify-changes.sh` decides `light` or full, and a skipped step is not a pass (the PR's Tier 1 says which steps ran and why the rest did not); a new script's `--self-test` goes on one of the two lists; the steps run cheapest first and a failing step stops the gate, which is then fixed within the retry budget; `--static` runs only the cheap checks and is not a gate pass; never pass a secret on an `xcodebuild` command line, and never read, print, create or commit the iOS secrets config; one heavy run at a time, through `scripts/heavy-run.sh`; `koverVerify`, the Room schema check and the shallow-clone check are gate steps; the local `pr-reviewer` verdict for HEAD must be recorded before the full gate, which refuses to start without it, and before every push, or the push hook refuses it (order `--static`, review, full gate: `agent-loop`, section 5).

- `./gradlew test` on its own runs zero tests; use the gate script and read counts from `allTests`.
- `./gradlew test` on its own runs zero tests. KMP tests only run under `allTests`. Use
  the gate script, not a hand-picked Gradle command, and read test counts from `allTests`.
- The gate decides whether to run the iOS steps from **committed** changes only
  (`git diff --no-renames <merge-base with origin/main> HEAD`). Uncommitted iOS edits won't trigger
  them, which is one more reason to commit first.

## The steps, bullet by bullet

Moved word for word from `pr-workflow`, `gate-steps.md` (which was moved word for word from its `SKILL.md`, "Tier 1: the local gate").
The lists and the reasons the first bullet names are in `config/workflow/scope.json`; the steps and their order in
`config/workflow/gate-steps.sh`.

- **`light`, `test-only` or full.** `scripts/classify-changes.sh` decides. `light` means no changed file can
  affect the Android or iOS build or their tests: docs, skills and agent files, CODEOWNERS, the
  reviewer's workflow and the tooling scripts under `scripts/`, except the scripts on its
  `heavy_scripts` list in `config/workflow/scope.json` (the ones a CI build or test step starts, the classifier, CI's helpers and the
  self-tests only the iOS job runs) and, for the gate only, its `gate_only_heavy_scripts` list (the gate,
  `heavy-run.sh`, `filter-xcode-log.sh`, `scrub-env.sh`: nothing in CI runs them, and their self-tests run in
  the always-run tooling job, so CI calls them light and the gate calls them full); a heavy script's reason is
  the `reason` of its entry there. `scripts/check-heavy-scripts.sh` (a gate step, and run first by the CI classification)
  fails when a script that a build or test step runs is not on the list (and when a CI step runs a gate-only one): add it to `heavy_scripts`. On `light`
  the gate skips the Gradle build and test steps and the iOS steps; the checks that need
  no build, among them the Kover floors and Room schema checks, still run. A full run adds the
  iOS steps when the committed diff touches iOS or shared code, or when the gate cannot read the
  diff. A skipped step is not a pass: the PR's Tier 1 says which steps ran and why the rest did not.
  `test-only` (`scripts/classify-changes.sh --test-scope`: every changed file is a test source) runs the tests
  of that package or module, with SwiftLint, detekt, `koverVerify` and, for Kotlin tests, Android lint, and
  skips the production framework, the iOS build, `assembleDebug` and the UI suites. Its exceptions
  (`iosApp/Packages/TestSupport/**`, `shared-uitest/**`, `androidTest/**`, `androidApp/core-testing`) and the
  full gate for any other path or a mixed diff are in `test_scope` of `config/workflow/scope.json`. An epic subtask is classified
  for `test-only`, for the UI scope and for the iOS steps from the integration tip it was brought up to (`subtask-merge.md`, step 6), and its narrowed
  pass writes no push marker.
  The files of `allowlist` are light, the files of `heavy_files` (`design/tokens.json`) are full for the gate and for CI, each with its `reason`.
- **Self-test of a new script.** Its `--self-test` goes on one of the two lists the gate and CI read
  (`scripts/checks/self-tests.sh` reads both): group `tooling` (CI's `tooling` job) on
  `scripts/checks/self-tests-tooling.list`, which `scripts/classify-changes.sh` treats as light, so
  a PR of tooling scripts and their registration stays light; an iOS group (CI's `ios-build` job) on
  `scripts/checks/self-tests.list`, a heavy file, when the script tests iOS-only things. Never into the
  Android build job; a job's name states what the job runs. `scripts/checks/self-tests.sh --check` fails
  on a script that has a self-test and is on neither list, and on another group in the tooling list.
- **The self-tests run in parallel.** The gate runs a group's script self-tests up to 8 at once
  (`WF_GATE_SELF_TEST_JOBS`, 1 for one after another), each with its own log, and prints one summary line per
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
  groups, `config/workflow/gate-steps.sh` the steps of each, and its `gate_expected_steps` the exact list the gate's self-test pins): the repo checks and script self-tests, the static checks of both
  platforms (SwiftLint, Android lint, detekt, then the coverage floors of the modules the diff changes: `coverage verify
  (static)`, every module when the floors or the settings cannot be read; last, when a changed file can change the shared framework's
  API, `swift api dump (static)`: that framework is built and compared with `config/swift-api/`), the checks before the long steps, the diff checks of group (w)
  (`gate wiring`, then `second project`), the unit tests of both, coverage verify and the builds, then
  the Android UI tests and the iOS UI tests. A step never runs before one it depends on. Before the long
  steps the gate stops on two problems of the machine: the missing iOS secrets config, and the dedicated
  UI-test emulator (`emulator-5560`) already attached (`scripts/check-ui-emulator-free.sh`; it never ends an
  emulator, the developer's own one does not trip it).
- **`workflow config`, `neutral check`, `gate wiring` and `second project`.** `workflow config` is a step of the repo checks, in every
  gate and every `--static`, light ones too: `scripts/check-workflow-config.sh --validate` (the settings in `config/workflow/` are valid
  and fit the repository), then `--base <merge-base>`, which prints a `WEAKER ...` line for each setting that became weaker; such a line
  does not fail the step, it is shown again at the gate's end and is for the reviewer (`config-changes` in the review input). No
  merge-base with `origin/main` fails it. `neutral check` (`scripts/check-neutral.sh`, about 2.5 s) is a step of the repo checks too,
  in every gate and every `--static`, light ones too, right before `self-test list check`: it fails on a term of this project in a
  method file and on a method script that `config/workflow/neutral-files.txt` lacks (`docs/epics/neutral-workflow.md`, V9); CI's
  tooling job runs its self-test. `gate wiring` (`scripts/checks/gate-wiring.sh`) plants one violation per repo check and static check
  in a scratch copy and fails when the gate does not stop on it, 3.5 to 4 minutes. It is group (w) of the engine, after the checks
  before the long steps and before the unit tests, and it runs only when the branch's own diff has a file that can disconnect a check
  (`GATE_WIRING_PATHS` in `config/workflow/gate-steps.sh`: every script, `config/workflow/`, detekt's and SwiftLint's settings,
  SwiftLint's pin, the Gradle build files and the version catalog), whatever the decision is, in a light gate too; otherwise a `skip`
  line says why. `second project` (`scripts/checks/second-project.sh`, 0.5 to 1.5 minutes) comes after it in group (w): it runs the
  method's files in a small project of another kind in a temporary folder on this machine, and runs only when the branch's own diff
  has a file of the method (`SECOND_PROJECT_PATHS` in `config/workflow/gate-steps.sh`: the entries of `config/workflow/neutral-files.txt`
  without the skills' text and the Markdown files other than the agents', with `config/workflow/` and the second project's own
  files), whatever the decision is; otherwise a `skip` line says why. A diff that cannot be read runs both, a list of method files
  that cannot be read runs both, and an epic subtask is judged by its own diff since the integration tip. Neither runs in `--static`,
  and `second project` is not a step of CI.
- **No UI suite on an epic subtask.** An epic subtask's gate (found as for `test-only`) runs no UI suite when its plan says
  `ui_risk: none` (`epic-orchestration`, `plan-format.md`, "UI-risky subtasks"). A marked subtask, a missing line or an unreadable plan
  runs the suites the UI scope names. It is a narrowed pass: no push marker. The integration branch and every ordinary branch are not affected.
- **iOS UI selection** (for an epic subtask since D7; for an ordinary branch too, owner decision of 2026-12-23, which weakens the gate: it ran the
  full suite there before). When the iOS UI suite runs anyway, `scripts/classify-changes.sh --ui-select` maps a change of
  `iosApp/Packages/{Route,Tracking,History}/**` to the UI-test classes that use that feature's screens (`ui_selection` of
  `config/workflow/scope.json`; a class is on every list whose screen it uses, whatever its folder is, in doubt on both), with
  `AccessibilityAuditUITests` and `LaunchUITests` in every selection. A changed UI-test class runs, two features are the union, and a file with
  the UI scope `none` or `android` does not count. Any other path, a helper file of the UI tests or something unreadable runs the full suite.
  - **A new, renamed or removed UI-test class changes the lists in the same PR**: read the class and list it under every feature whose screen it
    uses. The gate's `workflow config` step fails while a class is in no list (`scripts/classify-changes.sh --ui-classes`).
  - The iOS UI step fails when a selected class did not run (the two `SpecScreenshot` classes skip themselves; that counts as run for them only).
  - The gate prints the classes it left out (`left-out:`); Tier 1 of the PR names them. An ordinary branch's pass allows a push; a subtask's is narrowed.
  - An epic's integration branch, the release run and the full run on `main` stay full, and so does the Android suite.
  - **A miss**: when the full run on `main` is red in a class that a PR since the last green run left out, the run says "missed by the selection" with
    the PR (`scripts/ui-selection-misses.sh`), and the class joins the list. Two misses in 30 days switch the selection off until the owner decides.
- **Unit-test files call for no UI suite** (owner decision of 2026-12-23). The `src/test/` folders of the Android modules, `androidApp/core-testing/`,
  `iosApp/Packages/*/Tests/`, `iosApp/Packages/TestSupport/` and the unit-test source sets of `domain`, `data`, `core` and `shared` have the
  UI scope `none`: no UI suite builds or runs them. With other changed files, those files decide which suites run.
- **Basic UI tests for a diff of only gate scripts, tooling and settings** (owner decision of 2026-12-23; it weakens the gate, which ran both full
  suites for such a diff before). On an ordinary branch whose every changed file is listed in `ui_basic` of
  `config/workflow/scope.json` or has the UI scope `none`, `scripts/classify-changes.sh --ui-basic` names a few tests per platform: both UI steps
  still run, with these tests only, and the pass allows a push. A UI step fails when one of these classes had no test that ran and passed
  in that run (a skipped test does not count), so a green runner that tested nothing stops the gate. The Android run then has no
  process-death test and no minified-app smoke test. A script that runs the UI tests (`android-ui-tests.sh`, `ios-ui-tests.sh` and the
  scripts they and the framework build go through), `config/ui-test-limits.properties` and any path that is not listed run everything, and so do
  an epic's integration branch, a diff that cannot be read and an unusable answer. Tier 1 names the classes that ran.
- **The Android UI suite stays full for feature changes** (owner decision of 2026-12-23): choosing its classes by feature would save about 12
  minutes a month. **Revisit it when the time inside its tests grows past about 5 minutes** (76 s in December 2026, of a step of about
  220 s; the rest is the emulator, the builds and the smoke test, which a selection does not save): report it to the owner then.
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
  What counts as heavy here, as `scripts/heavy-run.sh`'s header said it before the method was made neutral (epic
  `docs/epics/neutral-workflow.md`, S9b), word for word: "./gradlew (any task), xcodebuild, scripts/build-kmp-framework.sh and
  scripts/pre-push-check.sh (which starts itself under this script, so a bare run of the gate is covered). A subagent in a
  worktree runs its module's tests the same way: `scripts/heavy-run.sh ./gradlew :<module>:testDebugUnitTest`."
- **Time limits.** `scripts/run-limited.sh` kills a command's process group when its limit is hit; in this project that group is
  "xcodebuild, Gradle, the emulator, the simulator's test runner", and "CI's iOS job runs each package's `xcodebuild test` through it
  (.github/workflows/ci.yml, "Run iOS package tests"), so a silent package is killed and named" (its header before S9b, word for word).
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
  a push or PR of a queue entry's branch that `scripts/queue/queue.sh may-push` refuses (`agent-loop`,
  `queue.md`, "The push hook"). A terminal push by the human is not seen by the hook, unchanged. When to run it and record it (after the last commit and `--static`, before the full gate, again after
  every new commit) is in `pr-review`, "Orchestrator's part". The full gate itself refuses to start without an
  `APPROVE` or `ESCALATE_TO_HUMAN` verdict for HEAD; the order and its reason are in `agent-loop`, section 5.

## The reviewer and the worker

`pr-reviewer` and `implementer` are this project's names of the reviewer and the worker agent (`reviewer_agent` and `worker_agent` in
`config/workflow/project.json`). Where a method skill says "the reviewer" or "the worker", it means them.

## The gate's cost, as measured here

- `--static` (the repo checks, the self-tests and the lint-type steps) takes about 5 minutes: 290 s on 2026-12-30, 244 s of it the
  78 self-tests (8 at once; 12 at once were no faster). It took 13 to 60 s in the gates of 2026-12-09, before
  `coverage verify (static)` (entry 424), which adds 10 to 13 s for a changed floored module whose unit tests rerun (core-ui,
  warm daemon, 2026-12-19) and under 2 s when they are up to date. `swift api dump (static)` adds 37 s after a change of one
  `domain` file (warm daemon, 2026-12-31) and under 1 s when the framework is up to date.
- In the gate of #570 (iOS only) the iOS UI tests took 760 s of the 882 s its steps took, and in the gate of #568 (Android only)
  the Android UI tests took 255 s of 313 s.
- Heavy runs: one at a time on this Mac (16 GB: two concurrent Gradle or `xcodebuild` runs took twice
  as long each and pushed swap up).

## Coverage ratchet

The method's rule ("a PR that adds tests raises the floor ...") is `pr-workflow`, "Coverage ratchet". This project has two ratchets,
Kover for the Gradle modules and one per iOS package:

- **Coverage ratchet.** A PR that adds tests to a module with a Kover floor raises that floor
  (its entry in `config/kover-floors.properties`, which its `build.gradle.kts` reads) in the
  same PR, to the module's measured line coverage
  (`./gradlew :<module>:koverLog`) minus 1 to 2 points, rounded down. Verify it once: set it 1
  point above the measured value, see `koverVerify` fail for that module, restore. Never lower
  a floor to make a PR pass. If coverage barely moves because the remaining code needs
  infrastructure that isn't available, say so in the PR instead of padding tests.
  `scripts/check-kover-floors.sh` (gate and CI) fails when a floor is lower than on the base,
  when a module whose `build.gradle.kts` reads the file has no entry, when an entry has no
  such module, and when a floor's entry is gone while the module that held it still exists.
  Lowering a floor is not supported by the mechanism: it needs a human PR that
  changes the script. A new module's first floor is a new entry plus the same read in its
  `build.gradle.kts`.
  The iOS packages have the same ratchet in `config/ios-package-coverage-floors.properties`: each
  package's line coverage of its logic files (the view files are its `exclude.` lines),
  printed and enforced by `scripts/check-ios-coverage.sh --results` after the package tests (gate
  and CI's `ios-build`), its floors checked against the base by `--base`. A PR that adds Swift
  tests raises that floor the same way (the measured value is the gate's "iOS package coverage"
  line), and a PR that adds a view file adds it to its package's `exclude.` line.
  The root `README.md` shows both files' floors in its coverage table: a PR that changes a floor changes its number there too, or
  `scripts/check-kover-floors.sh` fails.

## The tools' rules of the retry budget and of the gate's environment

- Environment failures are not attempts. Report them right away rather than working
  around them: SwiftLint not installed, no Xcode/simulator, Gradle daemon or network
  errors, a failure that reproduces on a clean `main`.
- Never "fix" a gate failure by editing lint/Detekt/SwiftLint config, adding
  `@Suppress`/`swiftlint:disable`, excluding a test or skipping a step. That trades a gate
  failure for a boundary violation (see "Boundaries", `SKILL.md`).

## CI's build steps and the gate's scrubbing

- **CI's `xcodebuild` steps don't scrub the environment or filter the log; the gate does.**
  The gate removes secret-looking variables (`scripts/scrub-env.sh`, because "xcodebuild logs the environment of the scheme
  pre-action and of the Run Script phase", as its header said before S9b of `docs/epics/neutral-workflow.md`) and filters the
  `export` dump out of the `xcodebuild` output (`scripts/filter-xcode-log.sh`). CI's
  `xcodebuild` steps do neither. Decided 2026-10-18 to leave CI as it is: the iOS jobs hold
  no secret (`ci.yml` references no `secrets.`, and the generated configuration file
  contains a placeholder key only), and GitHub masks real secrets in logs. If a secret is
  ever given to an iOS job, scrubbing and filtering become required first, with
  `set -o pipefail` in the step, because the default macOS `run:` shell has no pipefail.
