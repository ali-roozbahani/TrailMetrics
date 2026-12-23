# scripts/

One line per script. `scripts/checks/scripts-index.sh --check` (gate and CI's `tooling` job) fails
when a `*.sh` or `*.py` file under `scripts/` (outside `*-fixtures/` folders) has no line here, or
a line names a file that does not exist. Each script's header says how to run it.

## The gate

- `scripts/pre-push-check.sh`: the local gate's engine; must pass before any push (`pr-workflow`, "Tier 1"). The steps are this project's, in `config/workflow/gate-steps.sh`; the engine keeps the order of the groups, the stop, the passes and the records. It runs the steps cheapest first (repo checks and self-tests, `scripts/check-neutral.sh` among them, static checks of both platforms, unit tests, builds, UI tests), with group (w) after the static checks: `scripts/checks/gate-wiring.sh` when the diff has a file that can disconnect a check, `scripts/checks/second-project.sh` when it has a file of the method (`config/workflow/neutral-files.txt`); it prints one line per step, keeps each step's full log in `gate-logs/<run>/` of the state folder (`state_dir` of `config/workflow/project.json`) and stops at the first failed step, whose failure block it prints. `--static` runs only the repo checks, self-tests and static checks and is not a gate pass (`STATIC_EXIT`); the full gate of the same commit and scope does not repeat them. A `test-only` diff (every changed file a test source, `scripts/classify-changes.sh --test-scope`) runs only those tests, with SwiftLint, detekt, `koverVerify` and, for Kotlin tests, Android lint, and skips the production framework, the iOS build, `assembleDebug` and the UI suites, each with a `skip` line; an epic subtask is classified for it from the integration tip (its branch name and the local `feature/epic/<slug>`), and that narrowed pass is recorded in `.gate-passed-heads` but writes no push marker. When the iOS UI suite runs for an ordinary branch or an epic subtask (found the same way), the iOS UI step runs only the classes `scripts/classify-changes.sh --ui-select` maps the diff to (the full suite for any other path, a mixed diff, any doubt or a selection that is switched off; the Android suite is never narrowed), and fails when one of them did not run. An ordinary branch's pass allows a push; a subtask's is narrowed: recorded, no push marker. For a diff of only gate scripts, tooling and settings on an ordinary branch (`--ui-basic`) both UI steps run a few basic tests, fail when one of them did not run, and the pass allows a push.
- `scripts/heavy-run.sh`: runs one heavy command (Gradle, xcodebuild, the gate) under the machine-wide lock, so only one runs at a time; a run that waits says for how long, and every run appends to an event log (`--log`).
- `scripts/android-ui-tests.sh`: runs the Android instrumented tests (`androidApp/app/src/androidTest`) once on a dedicated headless AVD of its own (`TrailMetrics_UITest`, port 5560, `ANDROID_SERIAL` pinned; the developer's emulators are never touched), under `heavy-run.sh`; prints the pins of the run; `--tests <class>` runs one class. It stops before the emulator starts when `MAPS_API_KEY` is empty or missing, and never prints the key. A run that does not pass keeps the device log (`adb logcat -d` after the failed run or phase) in `--logcat <file>` or next to the gate's step log (`TM_UI_STEP_LOG`), and next to it the device log streamed from the emulator's start (`-stream.log`, which survives a reboot), the emulator's own log (`-emulator.log`) and the boot reason and kernel crash records (`-boot.log`); a passing run keeps none of them (`--self-test`: the keep rules and the key check). The gate runs it when the diff's UI scope includes Android (`tm-testing`, "Rules for `androidTest`").
- `scripts/ios-ui-tests.sh`: runs the iOS UI tests (scheme `TrailMetricsUITests`, all of them, or the classes or tests named by `--tests <TrailMetricsUITests/Class[/method]>`, repeatable, in one `xcodebuild` run) once on a dedicated simulator of its own (`TrailMetrics_UITest`, pinned to the iPhone 17 device type and the iOS 26.5 runtime, shut down and erased before each run; other simulators are never touched); builds the test-only framework variant, filters the log, prints the pins of the run; no retry. With `--sim-log <file>`, or the gate's step log in `TM_UI_STEP_LOG`, it captures the simulator's log of the app, Live Activity and App Intents processes during the run (bounded by `log stream --timeout` and a stop that checks the stream ended) and deletes it when the run passes, so only a run that did not pass keeps it (`--self-test`: the capture). The gate runs it, under `heavy-run.sh`, when the diff's UI scope includes iOS (`tm-testing`, "Which test goes where").
- `scripts/run-limited.sh`: `<seconds> <command>...` runs a command with a hard time limit and kills its process group when it is hit (exit 124); the gate's and the main run's UI-test steps use it.
- `scripts/main-ui-run.sh`: the full UI run of both platforms on `origin/main`, decided by the script (`--auto`, `--due`, `--status`, `--run`, `--release`): due when main has code changes since the last full run, whose SHA it keeps, and before a release; a red keeps the logs and adds the queue entry `main-ui-red-<sha>` (`agent-loop`, section 9).
- `scripts/ui-selection-misses.sh`: the misses of the iOS UI selection: `scripts/main-ui-run.sh` asks it after a red run whether a pull request since the last green run left the failed class out (`--record`, "missed by the selection"); two misses in 30 days switch the selection off until the owner decides (`--allowed`, `--status`, `--on`).
- `scripts/ui-flake.sh`: records every UI-test run of the gate and of the main run (`--record`) and detects a local flake by itself: a pass after a failure of the same suite on the same platform with no change in that platform's UI scope in between (a pass of an iOS UI selection, `--selected`, is not counted as the pass of a flake); `--pending`, `--pending-count`, `--logged <id>`. Counted and logged like a CI flake, never retried (`pr-workflow`, "Flake log", "Local UI flakes").

## Checks of a diff (gate and CI)

- `scripts/classify-changes.sh`: decides `light` or `full` for the gate and CI (and, with `--ui-scope`, which platform's UI tests a diff needs: android, ios, both or none; docs, skills, unit tests, tooling scripts, workflow files and the coverage floor files are none) (and, with `--ui-basic`, whether the diff has only gate scripts, tooling and settings, `basic` with the few UI tests per platform that the gate then runs, or `full`) (and, with `--test-scope`, `test-only` with the Gradle tasks and iOS packages whose tests run when every changed file is a test source, or `full`; the rules and exceptions are in its header) (and, with `--ui-select`, the iOS UI-test classes the diff of a branch or an epic subtask maps to, `select` with `class:` and `left-out:` lines, or `full`: Route, Tracking and History map to the classes that use their screens, a changed UI-test class runs, AccessibilityAuditUITests and LaunchUITests are in every selection, a file that cannot affect the iOS UI tests does not count, any other path or a mix with one is `full`; the lists are `ui_selection` of `config/workflow/scope.json` and are checked against HEAD's UI-test sources) (and, with `--ui-classes`, whether every UI-test class is in a list) (its rules, each with its reason, are in `config/workflow/scope.json`: a file of its `allowlist` is light, the entries of `heavy_files` and `heavy_scripts` stay full, those of `gate_only_heavy_scripts` stay full for the gate and are light in CI; `--ci` classifies as CI does).
- `scripts/check-workflow-guard.sh`: the gate step that keeps the agent from pushing a change only the owner pushes: a diff touching `.github/workflows/pr-review.yml`, or adding a reference to `secrets` in any workflow file, fails; every other workflow change passes (`agent-loop`, section 5). `--base <ref>`; `--self-test`.
- `scripts/check-ui-emulator-free.sh`: fails when the dedicated UI-test emulator (`emulator-5560`) is already attached, which the Android UI tests refuse; the gate runs it before its long steps when the UI scope includes Android; never ends an emulator; `--self-test`.
- `scripts/check-full-clone.sh`: fails on a shallow clone (CI's checkout is exempt); the gate's first check, with the fix.
- `scripts/check-ci-triggers.sh`: the gate step that fails when a `push` trigger of a workflow names a branch that can have a pull request (only `main` may); `--self-test` runs its fixtures and the committed workflows, so CI's tooling job enforces it too.
- `scripts/check-ci-triggers.py`: the logic of `check-ci-triggers.sh`.
- `scripts/check-heavy-scripts.sh`: fails when a script that a build or test step runs is not on that list, or a CI step runs a gate-only one.
- `scripts/check-heavy-scripts.py`: the logic of `check-heavy-scripts.sh`.
- `scripts/check-board.sh`: `BOARD.md`'s record format, Order/After, dangling mentions, and (`--base`) a deleted record's slug still named elsewhere; `--next` prints the record to take.
- `scripts/check-board.py`: the implementation behind `check-board.sh`.
- `scripts/check-roadmap-links.sh`: the links between `docs/roadmap.md`, `design/`, `BOARD.md` and `docs/epics/`, both ways; an unreadable source fails it.
- `scripts/check-roadmap-links.py`: the implementation behind `check-roadmap-links.sh`.
- `scripts/check-protected-paths.sh`: classifies a diff or files as protected from `.github/CODEOWNERS`; `--validate` checks the file.
- `scripts/check-protected-paths.py`: the implementation behind `check-protected-paths.sh`.
- `scripts/lib/project-config.sh`: the only reader of the project's settings, `config/workflow/project.json` (accounts, agents, required checks, platforms and their UI suites, secret files, shared daemons, open skill folders): sourced by the Bash scripts, or run with `--get <key>` and `--list <key>`; it finds the project from git and fails closed (non-zero, one line on stderr, nothing on stdout); `--self-test`.
- `scripts/check-workflow-config.sh`: `--validate` fails when a file in `config/workflow/` has the wrong form or does not fit the repository; `--base <ref>` prints one `WEAKER <file>: <what>: <old> -> <new>` line per setting that became weaker since that commit (for the reviewer; it does not fail on them); `--root <dir>` judges another tree; a gate step runs both; `--self-test`.
- `scripts/check-workflow-config.py`: the implementation behind `check-workflow-config.sh`.
- `scripts/check-kover-floors.sh`: the Kover floors in `config/kover-floors.properties` only go up.
- `scripts/check-kover-floors.py`: the implementation behind `check-kover-floors.sh`.
- `scripts/check-ios-coverage.sh`: the iOS packages' logic-file line coverage against `config/ios-package-coverage-floors.properties` (`--results`, after the package tests), and that file's floors only go up (`--base`).
- `scripts/check-ios-coverage.py`: the implementation behind `check-ios-coverage.sh`.
- `scripts/swiftlint-pin.sh`: the pinned SwiftLint version (`config/swiftlint.pin`): `--check` for the gate, `--install <dir>` for CI (sha256 verified); `--self-test`.
- `scripts/check-no-println.sh`: fails on a `println(` or `print(` in production Kotlin, which detekt cannot see; `--self-test`.
- `scripts/check-ios-version-settings.sh`: fails when the iOS project's `MARKETING_VERSION` values, or its `CURRENT_PROJECT_VERSION` values, are not all equal, naming two that differ; `--self-test`.
- `scripts/check-swiftlint-disable-reason.sh`: fails on a `swiftlint:disable` comment under `iosApp/` with no ` - <reason>`, which SwiftLint accepts; `--self-test`.
- `scripts/check-design-tokens.sh`: the colors in the code (Android's `Color.kt` and `Theme.kt`, iOS's `Colors.xcassets` and `TrailColor.swift`) equal the color tokens of `design/tokens.json`, light and dark, and no production Kotlin under `androidApp/` reads a Material color role without a token; `--self-test`.
- `scripts/check-design-tokens.py`: the implementation behind `check-design-tokens.sh`.
- `scripts/check-room-schema.sh`: Room schema files are append-only, a version bump has its migration and test.
- `scripts/check-room-schema.py`: the implementation behind `check-room-schema.sh`.
- `scripts/check-skill-rule-changes.sh`: lists removed or rewritten rule lines in skills and `CLAUDE.md` files, and front-matter changes in the five reference skill folders.
- `scripts/check-skill-rule-changes.py`: the implementation behind `check-skill-rule-changes.sh`.
- `scripts/check-ios-scope.sh`: self-test of the gate's iOS scope: the engine's block that reads the changed files (`scripts/pre-push-check.sh`) and the iOS scope block of its steps file (`config/workflow/gate-steps.sh`).
- `scripts/check-ios-scope.py`: the implementation behind `check-ios-scope.sh`.
- `scripts/check-neutral.sh`: a gate step (repo checks): fails on a term of this project (from the settings, `config/workflow/scope.json` and the `term` lines of `config/workflow/neutral-files.txt`) in a method file, and on a method script that `neutral-files.txt` lacks; `--self-test`.
- `scripts/check-variant-api.sh`: the test-only framework variant's API against production's.
- `scripts/check-production-framework.sh`: no test-only Kotlin in the production framework.
- `scripts/check-swift-api.sh`: the Swift-visible API of the production framework equals the dump in `config/swift-api/`.
- `scripts/check-no-analytics-linked.sh`: no analytics or advertising-ID code in the built apps (merged Android manifest, iOS symbols and links).
- `scripts/check-localized-strings.sh`: self-test of the SwiftLint rules against hardcoded user-visible strings.
- `scripts/check-optional-try.sh`: self-test of the SwiftLint `optional_try` rule.
- `scripts/checks/self-tests.sh`: runs and checks the lists of script self-tests, `scripts/checks/self-tests-tooling.list` (light) and `scripts/checks/self-tests.list` (the groups only the iOS job runs, heavy).
- `scripts/checks/scripts-index.sh`: checks this index against the scripts under `scripts/`.
- `scripts/checks/gate-wiring.sh`: plants one violation per repo check and static check of the gate (and one per group of script self-tests) in a scratch copy, runs the gate's `--static` there with only that step really executed, and fails when the gate does not stop at it, when a step has no planted violation (the table at its top) or when a listed step is gone; runs under `heavy-run.sh`; the full gate runs it when the diff has a script, a file of `config/workflow/` or `config/detekt/`, a SwiftLint setting, a Gradle build file or the version catalog; last line `GATE_WIRING <ok|FAILED> <n> steps <seconds>s`; `--self-test`.
- `scripts/checks/second-project.sh`: a gate step of group (w), never CI's: copies the method's files (`config/workflow/neutral-files.txt`) out of the repository and runs them on a small project of another kind in a temporary folder (its own HOME, a local bare `origin`, a fake `gh`, no network): settings and design folder, push hooks before and after the review and the gate, a review record, a green and a red gate, two queue entries, a worker stopped outside its paths, an epic subtask merged locally; the project's files are in `scripts/checks/second-project-fixtures/`; last line `SECOND_PROJECT <ok|FAILED> <n> cases <seconds>s`; `--self-test`.

## Review and PR description

- `scripts/review-task.sh`: prints the local `pr-reviewer`'s message.
- `scripts/gate-result.sh`: the result of a gate run, read from the gate's own `GATE_EXIT <n> HEAD <sha>` line, never from the exit code of what started it.
- `scripts/local-review-gate.sh`: records the local reviewer's report per commit and decides whether a push is allowed.
- `scripts/local-review-prepare.sh`: fills the review input directory, writes the reviewer's whole message to a file in it, and makes the review tree (`.git/review-tree`, a repository of its own that borrows the clone's objects: HEAD's files with the base's instruction files) that the reviewer runs from.
- `scripts/local-review-record-verdict.sh`: writes `.review-verdict` from the reviewer's recorded report after checking its format.
- `scripts/skill-changes-digest.sh`: what changed in the skills and `CLAUDE.md` files on `main` since a date.
- `scripts/check-pr-description.sh`: checks a description draft against the rules the local reviewer reads it by (headings, `Board:`, an ending on every follow-up bullet; `--final`: no placeholder, the gate's line `GATE_EXIT 0 HEAD <sha>` in Tier 1, with `--head` for that SHA, the attribution line); the local review preparation runs it.
- `scripts/post-pr-comment.sh`: posts a PR comment (the Merge check) with `gh pr comment`, verifies it exists through the REST API, falls back to REST, and fails when neither left it.
- `scripts/set-pr-body.sh`: sets a PR's description from a file through the REST API.
- `scripts/review-input-check.sh`: a mechanical copy of the reviewer's input checks; its self-test runs them on a clone, a worktree and the tree CI builds.

## CI: after a push

- `scripts/ci/pr-base.sh`: the PR's base commit for CI's base-comparing steps (validated, fetched when missing).
- `scripts/wait-for-checks.sh`: waits for a commit's check runs (`--expect-head <sha>` after a push). The one exception: a GitHub-managed run (a workflow under `dynamic/`, such as Automatic Dependency Submission's `submit-gradle`) is never waited for or judged, here and in `scripts/queue/watch-prs.sh`, which reads checks through it.
- `scripts/rerun-failed-once.sh`: re-runs a finished run's failed jobs, once.
- `scripts/cancel-head-ci.sh`: cancels the unfinished runs of an open PR's current head when a reviewer finding is going to be fixed.
- `scripts/main-ci-status.sh`: the last push runs on `main`, a green one marked `full`, `light`, `android-only` or `ios-only` (only a full run verifies anything older); `--ack <run id>` acknowledges every red run up to that id.

## Epics

- `scripts/epic/merge-subtask.sh`: the local merge of a subtask into the integration branch; refuses without a gate pass recorded for exactly that commit, an allowed local review, and the integration tip in the subtask branch.
- `scripts/epic/check-report.sh`: fails when a protected-path file that the run changed is not named in the report or the epic PR's description; with `--final-report` also when the report has no complete `Workflow review` section.
- `scripts/epic/keep-device-log.sh`: keeps the device log of a verification run that did not end as expected in the run record, before the next run clears it.
- `scripts/epic/start-check.sh`: the start check of an epic run (`running-an-epic.md`, step 1, items 2 to 6) as one command, and with `--plan <file>` the plan's checks for its author before the owner approves it (`plan-format.md`).
- `scripts/epic/start-check.py`: the implementation behind `start-check.sh`.

## The PR queue (local, serial)

- `scripts/queue/queue.sh`: the queue file of follow-up PRs; `next` says what to build, push or wait for; `may-push` says whether a branch may be pushed now; `waiting` lists the entries that wait for the owner.
- `scripts/queue/watch-prs.sh`: the bot's open PRs once, or waits for the first merge, close, new head, fall-behind or finished checks.
- `scripts/queue/update-branch.sh`: asks GitHub to update a PR branch that fell behind and checks the update is merge-only.
- `scripts/queue/merge-only-check.sh`: proves a merge commit only moved its branch's base.
- `scripts/queue/local-verdict-for-head.sh`: the local review that holds for a PR head over merge-only updates.
- `scripts/queue/gate-evidence.sh`: whether the local gate passed on a PR's current head (merge condition 6): the head is in `.gate-passed-heads` and Tier 1 quotes `GATE_EXIT 0 HEAD <sha>`.

## Subagents (the orchestrator's tools, `agent-loop`, "Subagents")

- `scripts/subagent/worktree.sh`: creates an implementer's git worktree from a local branch with its allowed paths, takes its commits back into the task branch, removes it.
- `scripts/subagent/guard.sh`: the implementer's own PreToolUse hook (its agent file names it): keeps it in its worktree and allowed paths, away from the git commands that send, fetch or change config, `gh` and the orchestrator's scripts, also while the session is in the review tree; after a first block, the worker reads and writes only its own paths and runs only an allowlist of shell forms. Records every call and block in a log the orchestrator reads with `--log`.

## Claude Code hooks (named by `.claude/settings.json`)

- `scripts/claude-hooks/block-git-push.sh`: blocks a push or PR creation without a gate pass on HEAD (the pass marker holds its SHA), a verdict and the `gh` credential helper.
- `scripts/claude-hooks/require-local-review.sh`: records the local reviewer's report; blocks a push or PR creation it does not allow, and one of a queue entry's branch that `queue.sh may-push` refuses.
- `scripts/claude-hooks/block-branch-create-while-merged-branches.sh`: blocks a new branch while merged local branches remain.

## Build and local tools

- `scripts/build-kmp-framework.sh`: builds the KMP XCFramework for iOS when its inputs changed (Xcode build phase, gate, CI); `--self-test` (a scratch tree with a fake `gradlew`).
- `scripts/filter-xcode-log.sh`: drops Xcode's environment dumps from `xcodebuild` output.
- `scripts/scrub-env.sh`: removes secret-looking variables from the environment (sourced by the gate).
- `scripts/prune-merged-branches.sh`: deletes the local branches whose PR is merged, and those with no PR whose tip came to `origin/main` through a merge (an epic's subtask branches).
- `scripts/perf/android-tracking-2h.sh`: `<output dir> [--minutes <n>]`, the two-hour tracking measurement on the gate's AVD (`tracking_2h_memory_mb`, `tracking_2h_cpu_pct`, `docs/performance/android-tracking-2h.md`): boots the AVD, installs the `benchmark` build, starts a session through the UI, feeds one fix per second with `adb emu geo fix` along `scripts/routes/sample-loop.csv`, samples total PSS and the process's CPU time every 60 s under `scripts/heavy-run.sh`, and writes the samples and a summary; makes one Directions request (the route). Run on request, never by the gate.
- `scripts/perf/cold-start-compare.sh`: `--before <commit> --after <commit> --platform android|ios [--metric cold-start|first-map-frame] [--out <dir>]`, compares the cold start (or the first map frame) of two commits by the documented method (`docs/performance/android-cold-start.md`, `docs/performance/ios-cold-start.md`): two worktrees of its own, both built first, and one last line `SLOWER`, `NOT_SLOWER` or `NO_RESULT <why>` by a fixed rule. The Android cold start runs both builds on each of 4 fresh emulators, 4 blocks of 10 launches in alternating order, and is slower only when both pairs of starts are above +5% (about 27 minutes); every other comparison is 8 series of 20 launches in a fixed alternating order, a fresh emulator or a quiet simulator for each (about 40 minutes). Under `scripts/heavy-run.sh`; the logs of a failed try are kept. `--evaluate <dir>` prints the result of kept files again; `--self-test`. Run on request, never by the gate.
- `scripts/perf/measure-scope.sh`: `--base <ref>` or `--files <path>...`, prints which performance measurement a diff calls for, `cold-start: <android|ios|both|none>` and `first-map-frame: <...>`, with the files behind it (`docs/performance/README.md`, "When to measure"); with `--base`, a file that changed only in comments and blank lines is named and not counted; the gate prints it and never measures or fails on it; `--self-test`.
- `scripts/perf/ios-tracking-2h.sh`: `<output dir> [--minutes <n>]`, the two-hour tracking measurement on the gate's simulator (`tracking_2h_memory_mb`, `tracking_2h_cpu_pct`, `docs/performance/ios-tracking-2h.md`): runs `LaunchPerformanceTests.test_trackingSession_staysRecordingForTheDuration` in Release, which starts a session through the UI and holds it, feeds one location per second with `xcrun simctl location set` along `scripts/routes/sample-loop.csv`, samples the app's physical footprint and CPU time on the host every 60 s, all under `scripts/heavy-run.sh`, and writes the samples and a summary; makes one Directions request (the route). Run on request, never by the gate.
- `scripts/simulate-route.sh`: walks an iOS Simulator along a GPS route from `scripts/routes/`; `--self-test` (a fake `xcrun`, routes in `scripts/simulate-route-fixtures/`).
- `scripts/dev/clean-agent-workspace.sh`: deletes the agent workspace's loose files of any name (drafts, logs, scratch scripts, diffs) and review records of finished work older than 3 days, and inside `queue/` the task texts of merged or dropped entries and the log lines of the guard and the heavy-run lock older than 3 days. It never deletes state or what an open entry of the PR queue uses, and runs at the start of a task and whenever `queue.sh set` records an entry as merged or dropped.
