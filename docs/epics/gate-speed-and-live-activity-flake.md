# Epic: A faster gate, and the iOS Live Activity flake

- **Slug:** gate-speed-and-live-activity-flake
- **Integration branch:** feature/epic/gate-speed-and-live-activity-flake
- **Goal:** The local gate (`scripts/pre-push-check.sh`) costs less time on every run, and a green gate means what it means
  today. First, the iOS UI flake in `LiveActivityStopUITests` is reproduced within a fixed bound and handled as the owner
  chooses at this plan's review (S1). Then the gate stops paying for avoidable work: real sleeps in a self-test (S2), an
  unexplained ~55 s before the first iOS UI test (S3), full builds and UI suites for a diff that holds only test sources
  (S4), the full iOS UI suite for an epic subtask that touches one mapped feature (S5), and self-tests run one after another
  (S6, only if a parallel run is proven safe).
- **Out of scope:** everything listed under D9 (decided, and not in this epic); any change to CI (`.github/workflows/**`), to
  what runs on `main` or before an epic PR, or to the coverage floors; any product code change except what option A or B of
  S1 needs (there is none under A or C, see S1); any change to `BOARD.md` by a subtask (the orchestrator's board commit does
  that).
- **Approved by:** pending
- **S1 option:** pending (A, B or C, see "S1: the options"; the owner writes the choice here at the review, and deletes the
  `B only` entries of S1's `allowed_paths` if the choice is not B)
- **Status:** planned.
- **Source:** the gate speed report of 2026-12-05 (written by the agent in the session of that day, in the chat; the numbers
  quoted here keep its marks: "M" measured in that session, "L" read from the gate logs, "D" derived from M or L and not
  timed end-to-end; a number this plan adds is marked the same way), the owner's decisions of 2026-12-05 written below as
  D1 to D13, and the owner's decision of 2026-12-04 recorded in `CI_FLAKES.md` (`ios-ui-live-activity-background-stop-not-ended`,
  "Measurement"). The epic has no board record of its own (`running-an-epic.md`, step 1.2). It resolves the board record
  `flake-ios-ui-live-activity-background-stop-not-ended` (Order 44) only if S1 meets that record's Done when (D3, D12).

## Why an epic

The owner chose to run this as one epic (D1). The skill's own test (`epic-orchestration`, "Epic or single task?") calls a gate
or tooling change a single task; this plan follows the owner's choice and does not reopen it. What the epic form buys here:
the six changes share the gate's files (`scripts/pre-push-check.sh`, `scripts/classify-changes.sh`, `scripts/ios-ui-tests.sh`),
are integrated and gated one at a time on one branch, and reach `main` as one PR with one full gate and one full CI run.

## What the logs and the code show today (read on 2026-12-05, `main` at e541f5d4)

### (a) The iOS UI failures, split by #479's merge and by test (L)

#479 (`fix(ios): send a Live Activity update only when what it shows changes`) was merged at 2026-12-04 08:46 +01:00 as
52c778a1; its parent on `main` is 95c14628. The gate logs (`~/agent-workspace/gate-logs/`, 151 runs from 2026-12-01 18:04 to
2026-12-05 17:16; older logs are pruned after 3 days) give, per run that had an iOS UI step (L, counted again for this plan):

| Runs with an iOS UI step | before #479's merge | after #479's merge |
|---|---|---|
| both scopes (Android and iOS UI): runs / failed | 32 / 11 | 9 / 0 |
| of those failures: `LiveActivityStopUITests` | 10 | 0 |
| of those failures: other | 1 (a time-limit kill before any test) | 0 |
| iOS scope only: runs / failed | 1 / 0 | 6 / 0 |
| **all gate runs with an iOS UI step: runs / failed in `LiveActivityStopUITests`** | **33 / 10** | **15 / 0** |

- Every `LiveActivityStopUITests` failure is the background case
  (`test_stopWithTheAppInTheBackground_discardsTheSession_leavesForTheRouteScreen_andEndsTheLiveActivity`, "The Live Activity
  was not ended"). The 10 match, one for one, the 10 occurrences that `CI_FLAKES.md` lists in the same window (29ce5490 to
  10d5af5d).
- The other failure (run of 2026-12-01 21:35, commit 269d346f) is the step killed at its 720 s limit before any test ended. The
  last line is the synthesized tap on "Resume" at 4.56 s of the first test.
- **Correction of the report:** the report said 9 of the 11 failures were in `LiveActivityStopUITests`. This recount, by each
  log's `Test Case '...' failed` line, finds 10 (L). The total of 41 both-scope runs and 11 failures is unchanged.
- Since #479: 15 gate runs with an iOS UI step and no failure of any kind (L). Every head the gate passed after the merge
  contains 52c778a1 (`git merge-base --is-ancestor` on `.gate-passed-heads`, M). The full UI runs on `main` since then are 52c778a1,
  45b8cc15, ad81c53f, 5dd257d9 and e541f5d4. iOS passed in all 5 (L); the one red run, 52c778a1, failed on Android.
- Before #479, this test failed in 10 of 33 gate runs with an iOS UI step, about 30 % (D). At that rate, 15 runs in a row with
  no failure has a probability of about 0.5 % (0.70^15, D). That is a strong sign the rate dropped. It is not the claim that the
  flake is fixed: D3 keeps the 30-gate rule for that claim.

### (b) What the capture of 2026-12-04 shows

The gate run of 2026-12-04 06:48 (commit 10d5af5d, #478, before #479) was the first failure with the simulator log capture on,
kept as `~/agent-workspace/keep-la-flake-20261204-simulator.log` (local times, read again for this plan):

- The app updated the Activity every 2 s (`Updating activity` at 07:01:32.288, 34.298, 36.331, 38.350, ...).
- The test's tap on Stop came at 07:01:34.308. The app's update had landed 6 to 10 ms before it (the app's line at .298;
  liveactivitiesd, chronod and SpringBoard received it at .299 to .302).
- The tap never became the intent: no `Handle action` and no `perform()` until the app exited 14 s later. The Activity stayed
  active and kept being updated. In a passing run, the intent's `perform()` and `Ending activity` follow about 1 s after the tap
  (`CI_FLAKES.md`, Notes).

### What the code does since #479 (read, not measured)

- `TrackingLiveActivityController.update(...)` sends nothing when the shown distance and speed are unchanged
  (`showsTheSame`). While Tracking, a heartbeat sends the last state again every 60 s (`heartbeatInterval`), with a stale window
  of 120 s.
- In the background case the scenario's location fake sends no fix. After Resume starts the Activity, the next update is the
  heartbeat 60 s later, so no update falls near the tap a few seconds after Resume (D, from the code and the test's steps;
  no capture shows it, because a passing run deletes its capture).
- This explains the 0 failures since #479 if the redraw is the cause. It also means the test no longer exercises the
  collision: a user whose shown distance changes during a session still gets an update each time it changes, so a tap can still
  meet a redraw. Whether a real device loses such a tap is not known (open point O4).

### The gate (the report's figures)

- A full both-scope gate takes 1207 s (median, 1073 to 1450, L): the iOS UI tests 697 s (619 to 769, L), the script self-tests
  242 s (213 to 310, L), the Android UI tests 117 s (L), the iOS package tests 64 s (L), the rest a few seconds each. An iOS-scope
  gate takes 1050 s (L), a light one about 256 s (L, almost all of it self-tests).
- The slowest self-test is the CI-wait one: 62 s (L), about 60 real 1-second sleeps (`WAIT_FOR_CHECKS_FAST_STEP=1`,
  `WAIT_FOR_CHECKS_SLOW_STEP=1`).
- The iOS UI step spends 107 to 128 s before the first test (L). About 55 s of that is accounted for: the Kotlin framework 2 s,
  the build 16 s, boot and bootstatus 32 s, the install 8 s (M). The other ~55 s is not measured (D).
- The iOS UI suite is 28 tests in 21 classes, run one after another: 578 s of test time (L, one run). `LiveActivityStopUITests`
  takes about 72 s: the background case 22.8 s on average (38 passing runs, L), the terminated case 48.9 s (48 runs, L).
- **A subtask's gate compares against `main`, not against the integration branch.** `pre-push-check.sh` takes
  `git merge-base HEAD origin/main` as its base (the `BASE_REF` computation, next to the iOS scope), so a subtask's diff holds every subtask merged before it
  (`subtask-merge.md`, step 6, says so for the iOS steps). This matters for S4 and S5: see O1.

## Decisions

D1 to D13 are the owner's (2026-12-05, from the task that asked for this plan, and 2026-12-04 where marked). They are not open. The
plan's own design choices are written in the subtasks, and the points the code makes unclear are under "Open points". The owner
approves the plan as written, or writes the change next to the number.

- **D1. The epic and its order.** One epic, six subtasks, in the order S1, S2, S3, S4, S5, S6. The order is decided. `depends_on`
  is set only where a subtask needs an earlier one's result.
- **D2. S1 comes first and is bounded.** It is the Live Activity flake (`LiveActivityStopUITests`, count 13 in `CI_FLAKES.md`).
  It goes first because every later gate pays for it. The plan states (a) and (b) above before any option. It gives the options,
  the evidence each needs and a recommendation, but does not choose: the owner chooses at this plan's review. The options include
  at least an app-side fix (if the app can cause the lost tap), a test-side mitigation that says what the test no longer proves
  and logs every retry, and "not reproduced". The reproduction is bounded: method, number of iterations and wall time are named,
  and the simulator log capture is kept for each failure. When the bound is reached with no failure, S1 ends as "not
  reproduced", the record stays open, and the run goes on with S2 to S6.
- **D3. S1's acceptance, and the 30-gate rule.** The acceptance is the record's Done when (5 consecutive local runs of the iOS
  UI suite) plus the evidence the chosen option needs. The rule of the owner's decision of 2026-12-04 stays for any claim that
  the flake is fixed: 30 gate runs in a row without this failure, counted from #479's merge (no extra gate runs for it), or a
  capture that rules the redraw out.
- **D4. S2: the CI-wait self-test does not sleep for real.** The checks it makes stay. Acceptance: its time before and after,
  measured, and the same checks still fail when they should.
- **D5. S3: timestamps in the iOS UI step's log** (`scripts/ios-ui-tests.sh`), so the ~55 s before the first UI test can be
  attributed. Acceptance: one measured run, with a description that says where the time goes.
- **D6. S4: test-only classification in the gate.**
  - **The rule.** When every changed path is a test source, the gate runs only the tests of that package or module. It skips
    the production framework build, the iOS build, `assembleDebug` and the UI suites. This applies to ordinary PRs and to
    subtasks.
  - **Steps that stay on:** SwiftLint, detekt, `koverVerify`, and Android lint for Android test-only changes (whether lint reads
    test sources is not measured).
  - **Exceptions (decided):**
    - `iosApp/Packages/TestSupport/**` runs the tests of History, Route and Tracking;
    - `shared-uitest/**` runs the full iOS scope;
    - `androidTest/**` runs the UI suite;
    - `androidApp/core-testing` (`testImplementation` only) runs its dependents' tests.
  - **Everything else runs the full gate:** a path that is in no rule, and a mixed diff.
  - **Acceptance:** `classify-changes.sh` fixtures for every rule, every exception and the unknown path, plus the self-test,
    done the way the existing fixtures are; and the saving measured on one real test-only change.
- **D7. S5: UI test selection by changed path, for epic subtasks only.** Not for ordinary PRs, and not for the gate before the
  epic PR.
  - **The map:**
    - Route -> `Route/*` (5 classes);
    - Tracking -> `Tracking/*` (12 classes);
    - History -> `Details*` (2 classes);
    - Accessibility and Launch always run.
  - **The full suite runs** for anything in DesignSystem, SharedKit, TestSupport, the app target or shared Kotlin, and for any
    path without a map entry. Android UI stays unmapped.
  - **Acceptance:** fixtures for each mapped path, the unmapped path and a mixed diff; how the subtask-merge flow passes the
    selection; and the saving measured on one real Route-only, subtask-sized change.
- **D8. S6: the script self-tests in parallel, conditional.**
  - First find why one parallel run failed (the change-classification self-test; its log was overwritten). Then make that
    failure impossible (for example a shared temp path or shared state).
  - The gate switches to parallel only if the cause is found and 10 parallel runs in a row pass. Otherwise S6 ends without
    changing the gate and says why.
  - Skipping self-tests because "the diff has no script" is not allowed (some self-tests read files that are not scripts).
- **D9. Decided, and not in this epic:**
  - no parallel Android and iOS UI suites (Android failed 1 of 5 in parallel against 0 of 43 sequential, and ran up to 327 s
    against a limit of 420 s);
  - no ADR-002 change for the variant-switch recompile;
  - no single `xcodebuild` for all packages;
  - no dropping of the coverage report;
  - no skipping of the simulator erase;
  - no `xcodebuild -parallel-testing` for the UI suite (that comes separately, after the flake is understood).
- **D10. What does not change:**
  - the full gate before an epic PR;
  - the full UI run on `main`;
  - ordinary PRs with any non-test path (the full gate, as today);
  - what a green gate means.
- **D11. Measurement.** Every speed subtask records its before and after times, measured on this machine with nothing else
  running. Every figure in a description is marked measured or not measured.
- **D12. The board.** The epic has no board record of its own. Its Source names the record it resolves:
  `flake-ios-ui-live-activity-background-stop-not-ended`, Order 44, and only if S1 meets that record's Done when.
- **D13. This plan is a protected path** (`/docs/epics/`). The owner merges its PR, and the agent does not start the run.

## S1: the options (the owner chooses one at the review)

**What every option starts with: the bounded reproduction.**

- **Method.** The whole iOS UI suite, not the class alone. All 10 failures happened inside the full suite, and the test alone
  passed 3 times on 2026-11-29 on a failing commit (`CI_FLAKES.md`).
- **Command.** One iteration is
  `scripts/heavy-run.sh scripts/ios-ui-tests.sh --sim-log ~/agent-workspace/epics/gate-speed-and-live-activity-flake/keep-s1-repro-<n>-simulator.log`,
  on S1's branch (the integration tip, which is `main` with nothing merged yet).
- **Where it runs.** In the main clone, by the orchestrator: it is a measurement and writes no code. A worker's worktree
  would start with a cold DerivedData (not measured), and the run takes hours (O5).
- **The bound.** 12 iterations, or 2 h 45 min of wall time, whichever comes first (D: 12 × about 12.5 min, from the step's
  697 s median and the ~110 s before the first test, L). If the failure still happened at the old rate of about 30 %, 12 runs
  with no failure would have a probability of about 1.4 % (0.70^12, D). So a clean bound means the rate is lower, but
  it is not proof.
- **Each failure.** `ios-ui-tests.sh` keeps the capture when a run does not pass, and deletes it when it passes. The
  orchestrator reads it for the distance between the tap and the nearest earlier `Updating activity` line (the owner's
  measurement rule of 2026-12-04), and adds it as an occurrence in `CI_FLAKES.md`. Every iteration's result goes in the run
  record (`keep-run.log`, one `note` line each).
- **Done when.** The 12 iterations contain the record's 5 consecutive runs of the iOS UI suite when 5 of them pass in a row.

**Option A: the app-side fix is #479, shown with an old-code arm.**

- **What the app can do.** The capture shows that the app's update landed 6 to 10 ms before the lost tap. The app cannot see
  a tap coming, so its only lever is to send fewer updates. #479 already did that: a session that shows nothing new sends no
  update except the 60 s heartbeat. Under A, S1 writes no app code.
- **What it shows.** Whether the app's updates can cause the lost tap: the same bound (12 iterations or 2 h 45 min) runs
  again on 95c14628 (main just before #479) in a scratch worktree, through `scripts/heavy-run.sh`.
- **Evidence needed.**
  - at least 1 failure on 95c14628, whose capture has an `Updating activity` line within 50 ms before the lost tap;
  - 0 failures on the integration tip in the reproduction above.
  - With fewer than 1 failure on the old arm, A has shown nothing, and S1 ends as C.
- **Cost.** One more bound of about 2 h 45 min (D), with the heavy-run lock held, so every other gate waits.
- **What it still does not show.** Whether a moving session, which updates whenever the shown distance changes, loses taps
  on a real device (O4).
- **The record.** It closes only if the 30-gate count (D3, O6) has reached 30 by the board commit. Otherwise it stays open,
  with the arms' result in `CI_FLAKES.md`.

**Option B: a test-side mitigation (tap again while Stop is still there).**

- **It is built only if the reproduction fails at least once on the integration tip.** With no failure since #479 there is
  nothing to mitigate, and B would only remove the signal the 30-gate count reads. Then S1 ends as C, and that is reported.
- **What changes in the test** (`LiveActivityStopUITests`, both cases, through the `Springboard` extension in that file):
  - After the tap, the test waits up to 5 s for the Stop button to go. A passing run ends the Activity about 1 s after the tap.
  - If Stop is still there, it taps once more. That is the only retry.
  - Then `expectNoLiveActivity` runs exactly as today.
- **Every retry is logged:**
  - a line `LIVE_ACTIVITY_STOP_RETRY <test> <time>` printed into the test output (it lands in the gate's step log);
  - a summary line `ios-ui-tests: Live Activity Stop retries: <n>` that `scripts/ios-ui-tests.sh` prints from its own log at
    the end of every run, pass or fail;
  - each retry counted as an occurrence in `CI_FLAKES.md` (its count goes up);
  - a retry restarts the 30-gate count (O6).
- **What the test then no longer proves:** that one tap on the Live Activity's Stop ends the session and the Activity. A
  first tap that is lost (for a user: they tap Stop and nothing happens) passes, as long as the second tap works. The
  summary line and the `CI_FLAKES.md` count are what keep that visible. The test still proves that Stop, once it reaches the
  app, discards the session, ends the Activity and leaves for the Route screen.
- **Evidence needed:**
  - the reproduction's failure capture, showing the lost tap;
  - 5 consecutive suite runs after the change, each printing its retry count;
  - a reading of `stopFromLiveActivity` and its tests (`LiveActivityStopTests`) showing that a second intent after the first
    is harmless (both taps can reach the app if the first was only slow).
- **The rule this goes against.** B sits against the XCUITest flake rule D6 ("No retries ... red is red",
  `tm-testing`, `xcuitest-rules.md`). Choosing B is the owner's exception to it, written into that file next to D6 for this
  one test (O3).
- **The record.** It can close on the record's Done when ("the test ... is changed so it cannot [fail]"), but D3 still
  applies to any claim that the flake is fixed. So the board commit deletes the record only with the 30-gate count reached
  (retries count as occurrences); otherwise it stays.

**Option C: not reproduced (and the record stays open).**

- **What happens.** The reproduction runs on the integration tip. With no failure in the bound, S1 ends as "not reproduced".
  Its only commit is the `CI_FLAKES.md` update: the method, the 12 results, the wall time and the machine state, with the
  current 30-gate count. The record stays open, and the run goes on with S2.
- **If the bound does reproduce the failure under C,** S1 stops for the owner with the capture and its tap-to-update
  distance. That is new evidence, and the choice between A and B is the owner's to make again. The run goes on with S2 to
  S6, none of which depends on S1.

**Recommendation: C.**

- **Why C.** There have been 0 failures in 15 gate runs with an iOS UI step and in 5 full runs on `main` since #479 (L). The
  code gives a reason (no update near the tap in this scenario any more). The 30-gate count already stands at 15 (L) and
  grows with the epic's own gates.
- **Why not B now.** B would mitigate nothing measured, and it would hide the one signal that count reads.
- **When A is worth it.** Only if the owner wants the mechanism shown before the count closes the record (one more
  2 h 45 min bound, D).
- **If C reproduces the failure,** B is the fallback, and that is the owner's choice at that stop.

## Subtasks

```yaml
- id: S1
  title: Reproduce the Live Activity Stop flake within the bound and apply the owner's option
  branch: bugfix/gate-speed-and-live-activity-flake-live-activity-stop
  skills: [tm-testing, tm-ios, tm-robustness]
  depends_on: []
  gate_with: []
  duties:
    - the reproduction stays inside its bound (12 iterations or 2 h 45 min) and keeps the capture of every failure
    - every iteration goes through scripts/heavy-run.sh; nothing it starts outlives the run (simulator log streams included)
    - (B only) every retry is printed and summarized; nothing in the test hides a lost tap without a line in the log
  allowed_paths:
    - CI_FLAKES.md
    - iosApp/TrailMetricsUITests/Tracking/LiveActivityStopUITests.swift   # B only
    - scripts/ios-ui-tests.sh                                             # B only; protected (/scripts/ios-ui-tests.sh)
    - .claude/skills/tm-testing/xcuitest-rules.md                         # B only; the D6 exception line (O3)
  acceptance:
    - The reproduction ran by "S1: the options" (method, iterations, wall time, machine state written in CI_FLAKES.md and
      keep-run.log); every failure's capture is kept in the run record's directory and its tap-to-update distance is in
      CI_FLAKES.md.
    - The record's Done when - 5 consecutive local runs of the iOS UI suite - is shown, or S1 says that it is not.
    - The chosen option's evidence, as "S1: the options" lists it; under C with no failure, S1 ends as "not reproduced" and
      the record stays open.
    - No claim that the flake is fixed unless D3's 30-gate count (O6) is reached; the description states the count.
  tier2: none for A and C (no product or test code changes). For B, the UI test itself - LiveActivityStopUITests on the
    gate's simulator - with its retry count printed on every run.

- id: S2
  title: The CI-wait self-test runs without real sleeps
  branch: chore/gate-speed-and-live-activity-flake-ci-wait-no-sleep
  skills: [tm-testing]
  depends_on: []
  gate_with: []
  duties:
    - outside the self-test the wait still sleeps for real; a leaked override is ignored (as WAIT_FOR_CHECKS_VERDICT_CMD is)
    - the elapsed time the cases check is still counted from STEP, so every timing case (fast phase, slow phase, maximum) keeps
      its meaning
  allowed_paths:
    - scripts/wait-for-checks.sh               # protected (/scripts/wait-for-checks.sh)
    - scripts/wait-for-checks-fixtures/**      # protected (/scripts/wait-for-checks-fixtures/)
  acceptance:
    - The self-test's sleeps go through a seam that is honored only together with WAIT_FOR_CHECKS_SELF_TEST (for example
      WAIT_FOR_CHECKS_SLEEP_CMD); a new case shows a leaked override is ignored outside the self-test.
    - Every existing fixture passes with its expected output and exit unchanged.
    - Each check still fails when it should, shown by running the self-test against a copy of one fixture with a wrong
      `expected` (and one with a wrong `expected-exit`): both are reported FAIL.
    - Time of `scripts/wait-for-checks.sh --self-test`, 3 runs before and 3 after, measured (M), with the machine state.
  tier2: none - a tooling script; nothing user-visible changes.

- id: S3
  title: Timestamps in the iOS UI step's log, and where the time before the first test goes
  branch: chore/gate-speed-and-live-activity-flake-ios-ui-timestamps
  skills: [tm-testing]
  depends_on: []
  gate_with: []
  duties:
    - the run's result and exit status are unchanged; the timestamps never fail a run
    - the self-test's checks (capture start, bound, stop, delete on pass) still pass
  allowed_paths:
    - scripts/ios-ui-tests.sh                  # protected (/scripts/ios-ui-tests.sh)
  acceptance:
    - Every phase of the step before the first test has a start time in the log: the framework build, the simulator's
      shutdown, erase, boot and bootstatus, the capture's start, xcodebuild's start, the end of its build-for-testing, the
      install and launch where xcodebuild prints them, and the first `Test Case ... started` line.
    - One measured run of the step (the S3 gate's own iOS UI step) and a table in S3's description of where the 107 to 128 s
      (L) before the first test go, each figure marked M; what stays unattributed is said, not guessed.
    - `scripts/ios-ui-tests.sh --self-test` passes.
  tier2: none - a tooling script; nothing user-visible changes.

- id: S4
  title: Test-only classification in the gate
  branch: chore/gate-speed-and-live-activity-flake-test-only-gate
  skills: [tm-testing, epic-orchestration]
  depends_on: []
  gate_with: []
  duties:
    - fail safe as the classifier is today - an error, an unreadable list, a path in no rule or a mixed diff is the full gate
    - the steps D6 keeps on still run; a skipped step prints its reason and is not a pass
    - the light/full output and the --ui-scope output that CI and the gate read are unchanged for every existing fixture
    - an iOS test-only diff still builds the test-only XCFramework variant the package tests link (only the production
      framework is skipped, O10)
    - (O1, if the owner accepts it) an epic subtask is classified from the integration tip it was brought up to; every other
      base-compared check (Kover floors, Room schema, protected paths, iOS scope) keeps the merge-base with origin/main
  allowed_paths:
    - scripts/classify-changes.sh              # protected (/scripts/classify-changes.sh)
    - scripts/classify-changes-fixtures/**     # protected (/scripts/classify-changes-fixtures/)
    - scripts/pre-push-check.sh                # protected (/scripts/pre-push-check.sh)
    - scripts/README.md
    - .claude/skills/tm-pr-workflow/gate-steps.md            # protected (/.claude/)
    - .claude/skills/epic-orchestration/subtask-merge.md     # protected (/.claude/); step 6's sentence on the base (O1)
    - CLAUDE.md                                # protected (/CLAUDE.md); the hard-rule line on what the gate runs
  acceptance:
    - A new classifier mode (for example `--test-scope`, read by the gate like `--ui-scope`) prints, per diff, either
      `test-only` with the test tasks or packages to run, or `full`. The rules are D6's - test sources are `*/src/test/**` and
      `*/src/<target>Test/**` of a Gradle module other than androidTest, and `iosApp/Packages/<P>/Tests/**` - and so are the
      four exceptions.
    - Fixtures in scripts/classify-changes-fixtures/, in the existing format, for each rule (an Android module's src/test, a
      KMP commonTest, a KMP iosTest, an iOS package's Tests), each exception (TestSupport, shared-uitest, androidTest,
      core-testing), the unknown path, a mixed diff, two test-only modules (O2) and the fail-safe cases; `--self-test` passes.
    - The gate's self-test (`scripts/pre-push-check.sh --self-test`) has a case for each step sequence the new class runs (iOS
      test-only, Android test-only, KMP test-only) next to the existing full, light and --static cases.
    - The saving on one real test-only change, measured: a scratch branch with an added assertion in an existing test of
      iosApp/Packages/Route/Tests, gated once on the integration tip before S4 (full) and once after (test-only), with the
      step lines and the totals (M) and the machine state; the scratch branch is deleted afterwards and never merged.
    - The docs sweep: gate-steps.md, CLAUDE.md's hard-rule line and scripts/README.md say what the new class runs and skips.
  tier2: none - the gate's own behavior; nothing user-visible changes.

- id: S5
  title: iOS UI test selection by changed path for epic subtasks
  branch: chore/gate-speed-and-live-activity-flake-ui-selection
  skills: [tm-testing, epic-orchestration]
  depends_on: [S4]
  gate_with: []
  duties:
    - the selection applies only to an epic subtask's gate (detected as O1 says); an ordinary branch and the integration
      branch always get the full suite
    - a selected (narrowed) subtask pass is recorded for scripts/epic/merge-subtask.sh but does not write the push marker
      `.git/.pre-push-check-passed`, so no push can rest on it
    - any doubt (an unmapped path, a mixed diff, an error, no integration branch) is the full suite
  allowed_paths:
    - scripts/classify-changes.sh              # protected (/scripts/classify-changes.sh)
    - scripts/classify-changes-fixtures/**     # protected (/scripts/classify-changes-fixtures/)
    - scripts/pre-push-check.sh                # protected (/scripts/pre-push-check.sh)
    - scripts/ios-ui-tests.sh                  # protected (/scripts/ios-ui-tests.sh); more than one class per run
    - scripts/README.md
    - .claude/skills/tm-pr-workflow/gate-steps.md            # protected (/.claude/)
    - .claude/skills/epic-orchestration/subtask-merge.md     # protected (/.claude/); how the flow passes the selection
    - .claude/skills/tm-testing/xcuitest-rules.md
    - CLAUDE.md                                # protected (/CLAUDE.md); "the full UI tests of the platform ..." line
  acceptance:
    - The map of D7, from changed paths to UI-test classes - iosApp/Packages/Route/** -> the 5 classes in
      iosApp/TrailMetricsUITests/Route/; iosApp/Packages/Tracking/** -> the 12 in Tracking/; iosApp/Packages/History/** ->
      DetailsDeleteTwiceUITests and DetailsFailedDeleteUITests; AccessibilityAuditUITests and LaunchUITests always - and
      every other path (DesignSystem, SharedKit, TestSupport, iosApp/TrailMetrics/**, shared Kotlin, any path without an
      entry) the full suite; Android UI is never selected.
    - Fixtures for each mapped path, the unmapped path, a mixed diff (mapped plus unmapped: full), two mapped packages (O12)
      and the fail-safe cases; the gate's self-test has a case for a subtask with a selection, an ordinary branch with the
      same diff (full), and the narrowed pass that writes no push marker.
    - How the subtask-merge flow passes the selection is written in subtask-merge.md, step 6 (no argument to the gate if O1's
      detection is accepted; the gate prints the selection and why).
    - The saving on one real Route-only change of subtask size, measured: a scratch subtask branch of this epic with a small
      change in iosApp/Packages/Route/Sources, gated once before S5 (full suite) and once after (selection), with the iOS UI
      step's time and the gate's total (M) and the machine state; the scratch branch is deleted and never merged.
  tier2: none - the gate's own behavior; nothing user-visible changes.

- id: S6
  title: Find the cause of the parallel self-test failure, and run the self-tests in parallel only if it is gone
  branch: chore/gate-speed-and-live-activity-flake-parallel-self-tests
  skills: [tm-testing]
  depends_on: []
  gate_with: []
  duties:
    - the search for the cause is bounded (below); without a cause found, the gate is not changed
    - in parallel every self-test keeps its own log, the gate's failure block names the failed one, and the first failure
      still stops the gate (after the running ones end)
  allowed_paths:
    - scripts/pre-push-check.sh                # protected (/scripts/pre-push-check.sh)
    - scripts/classify-changes.sh              # protected (/scripts/classify-changes.sh)
    - scripts/classify-changes-fixtures/**     # protected (/scripts/classify-changes-fixtures/)
    - scripts/checks/self-tests.sh             # protected (/scripts/checks/)
    - .claude/skills/tm-pr-workflow/gate-steps.md            # protected (/.claude/)
  acceptance:
    - The search: up to 20 parallel runs of the gate's self-test set (8 at once, as the report measured), each run's logs in a
      directory of its own and kept, plus a reading of the change-classification self-test for state it shares (fixed temp
      paths, the main clone's git directory, files under HOME, the environment). About 25 min (D, from 74 to 75 s per
      parallel run, M).
    - When the cause is found - it is named with the evidence, the fix makes it impossible, and a case in the self-test shows it
      (for example two concurrent self-test runs); then 10 parallel runs in a row pass (M) and only then the gate runs its
      self-tests in parallel, with the time before and after (M).
    - When the cause is not found in the bound, or the 10 runs do not all pass - S6 changes nothing in the gate and its
      description says why, with the runs.
  tier2: none - the gate's own behavior; nothing user-visible changes.
```

## Waves

The wave rule of `spawning-subtasks.md` (ready, pairwise disjoint, at most 2 workers writing at a time, the plan's order of ids)
gives this schedule. The plan also reads disjointness as against the subtasks still in flight, not only within the ready set (O8).

- **Wave 1: S1 ∥ S2.** Disjoint: `CI_FLAKES.md`, and under B the test file, `ios-ui-tests.sh` and `xcuitest-rules.md`, against
  `wait-for-checks*`. S1's reproduction holds the heavy-run lock for up to 2 h 45 min, so S2's gate waits for it. That wait is
  not a failure.
- **Wave 2: S3 ∥ S4.** Disjoint: `ios-ui-tests.sh` against the classifier, the gate, `scripts/README.md`, two skill files and
  `CLAUDE.md`. Under B, S3 starts only after S1 is merged, because both write `ios-ui-tests.sh`.
- **Wave 3: S5.** It needs S4 (`depends_on`). It also writes `ios-ui-tests.sh`, so it waits for S3 too.
- **Wave 4: S6.** It shares `pre-push-check.sh` and the classifier with S4 and S5, so it runs after them.

No subtask touches the shared layer or the app, but a subtask's gate classifies its diff against `main` (O1). Its expected scope:

- **S1 under A or C:** light (`CI_FLAKES.md`).
- **S2:** light (a tooling script), unless S1 under B is merged before it.
- **S3:** full, with the iOS UI suite (`ios-ui-tests.sh` is a gate-only heavy script with UI scope `ios`).
- **Every subtask merged after S3, and S4, S5 and S6 in any case:** full (the classifier and the gate are heavy scripts), with
  the iOS UI suite from S3 on.

Those are about 20 min each (1207 s both-scope, 1050 s iOS-scope medians, L). This is what S4 and S5 cannot change for the
epic's own subtasks, because their diffs are scripts, not tests or one feature.

## Protected paths the subtasks touch

Checked with `scripts/check-protected-paths.sh --files` on 2026-12-05. Every protected entry is named exactly, or through the narrow
fixtures directory of one script. No `allowed_paths` entry opens a whole protected folder.

| Path | Protected by (CODEOWNERS) | Subtasks |
|---|---|---|
| `scripts/ios-ui-tests.sh` | `/scripts/ios-ui-tests.sh` | S1 (B only), S3, S5 |
| `scripts/wait-for-checks.sh`, `scripts/wait-for-checks-fixtures/**` | the file, `/scripts/wait-for-checks-fixtures/` | S2 |
| `scripts/classify-changes.sh`, `scripts/classify-changes-fixtures/**` | the file, `/scripts/classify-changes-fixtures/` | S4, S5, S6 |
| `scripts/pre-push-check.sh` | `/scripts/pre-push-check.sh` | S4, S5, S6 |
| `scripts/checks/self-tests.sh` | `/scripts/checks/` | S6 |
| `.claude/skills/tm-pr-workflow/gate-steps.md` | `/.claude/` | S4, S5, S6 |
| `.claude/skills/epic-orchestration/subtask-merge.md` | `/.claude/` | S4, S5 |
| `CLAUDE.md` | `/CLAUDE.md` | S4, S5 |
| `docs/epics/gate-speed-and-live-activity-flake.md` | `/docs/epics/` | the plan PR; the board commit (Status) |

Not protected: `CI_FLAKES.md`, `BOARD.md`, `scripts/README.md`, `LiveActivityStopUITests.swift`, and `tm-testing`'s
`xcuitest-rules.md` (the reference skills have ownerless CODEOWNERS lines; the rule-change signal still escalates a changed rule line).
The epic PR touches protected paths, so the owner merges it (D13, merge condition 6).

## Responsibilities moved

- **Responsibility:** deciding that a commit does not need the app builds and the UI suites. Old owner: the gate, which ran
  them for every diff that was not light. New owner: the classifier's test-only class (S4) and the UI selection (S5). Subtasks
  S4 and S5.
- **1. Lifetime.** Nothing the gate holds outlives a run. The pass record is the only state. A narrowed subtask pass (S5,
  and S4 for a subtask) writes the head to `.gate-passed-heads` for `merge-subtask.sh`, but not the push marker, so nothing
  pushes on it. Proof: the gate's self-test case of S5. An ordinary test-only pass (S4) writes both, as a full pass does
  today. Proof: the gate's self-test case of S4.
- **2. Ordering and timing.** The steps keep the decided order: cheapest first, the first failure stops the gate. A
  skipped step prints its reason. Proof: the self-test's step sequences.
- **3. External resources.** A skipped UI suite boots no emulator or simulator. The stray-emulator check and the secrets
  check run only before the steps that need them, as today. Proof: the self-test's sequences (no UI step, no check before
  it).
- **4. Threads and contexts.** Not applicable: shell steps, run one after another, except S6's parallel self-tests. Those
  each have their own log and temp state, and the proof is S6's 10 runs.
- **5. Exit paths.** The exits are a pass, a failure, an error in the classifier and an unreadable diff. The last two are
  the full gate (fail safe). Proof: the fail-safe fixtures of S4 and S5.

## Existing tests that pin behavior the epic changes

Searched by what they assert: the fixture directories of `classify-changes.sh` (`grep` for test-source paths: only
`ui-scope-shared-uitest-is-ios` names one), the step sequences in `pre-push-check.sh --self-test`, the fixtures of
`wait-for-checks.sh`, the self-test of `ios-ui-tests.sh` and of `scripts/checks/self-tests.sh`, and the UI tests of the Live Activity.

- **`scripts/classify-changes-fixtures/*`**, all 82 cases (light/full, `--ci`, `--github`, `--ui-scope`). Kept with their
  expected output unchanged. S4 and S5 add a mode and new cases; `ui-scope-shared-uitest-is-ios` stays `ios` (D6 keeps
  `shared-uitest/**` at the full iOS scope).
- **`scripts/pre-push-check.sh --self-test`**: the full, light and `--static` sequences. Kept. S4 and S5 add cases, and S6
  changes how the self-test steps run only if its condition holds. Then the "--static runs exactly (a) and (b)" cases must
  still pass.
- **`scripts/wait-for-checks-fixtures/*`**. Kept with the same `expected` and `expected-exit` (S2).
- **`scripts/ios-ui-tests.sh --self-test`**. Kept. Its checks match substrings, so a time prefix on a line keeps them (S3).
  S5 adds a case for several classes.
- **`scripts/checks/self-tests.sh --self-test`**. Kept (S6).
- **`LiveActivityStopUITests`** (both tests). Kept under A and C. Changed under B as "S1: the options" says: the single tap
  becomes a tap and at most one logged retry.

## Re-plan triggers

- **S1 under C reproduces the failure on the integration tip:** S1 stops for the owner with the capture (see option C). The
  other subtasks go on.
- **S4 finds a test-source path that a production build reads** (for example a test resource that the Room schema check or
  an app build step uses): stop. The owner decides whether that path leaves the test-only rules.
- **S5 cannot run several UI-test classes in one `ios-ui-tests.sh` run without a change outside its paths** (the scheme or
  the test plan in `iosApp/TrailMetrics.xcodeproj`): stop and ask.
- **S6 finds the cause outside its `allowed_paths`** (another self-test shares the state): stop. The owner adds that path,
  or S6 ends without a gate change.
- **The owner does not accept O1:** no re-plan. S4 and S5 apply to a subtask only when its diff against `main` qualifies, and
  their acceptance fixtures and measurements are made on that basis.

## Epic-level Tier 2 (on the integrated branch before merge to main)

- Nothing user-visible changes under options A and C: the epic changes the gate, its scripts, their docs and `CI_FLAKES.md`.
  Under option B it also changes one UI test, which the full gate before the epic PR runs.
- The automated proof is the fixtures and self-tests listed in each subtask, the measured before and after times, and the full
  gate of the whole branch (D10: always full before an epic PR, both UI suites).
- No human check. Each speed subtask's measurements are in its description and in the epic PR's "What changed", marked M or not
  measured.

## The epic's board commit (not a subtask)

The last commit of the integration branch (`tm-pr-workflow`, "Board", rule 5):

- **The record `flake-ios-ui-live-activity-background-stop-not-ended`** is deleted only if S1 met its Done when, the chosen
  option's evidence is in, and D3's count of 30 gate runs without the failure is reached (O6). Otherwise the record stays,
  with nothing changed in it, and `CI_FLAKES.md` holds S1's result.
- **This plan's `Status`** is set to `done`.
- **Follow-ups** found by the subtasks are queue entries after the epic (an agent-doable one, or an owner one with its
  question), never records (`tm-pr-workflow`, "Board", rule 1).

## Open points

- **O1. A subtask is classified against `main`, so D6 and D7 would rarely apply to a subtask.**
  - **What the code does.** `pre-push-check.sh` takes `git merge-base HEAD origin/main` as its base (the `BASE_REF` computation, next to the iOS scope). After any
    earlier subtask that changed a non-test file, a subtask's diff is mixed, so S4's test-only class never applies. After
    any shared-layer subtask, every later subtask gets the full UI suite, so S5's selection never applies.
  - **The smallest change proposed (S4 makes it, S5 uses it).** The gate detects an epic subtask by itself, with no new
    argument (the hooks match the gate's command text, so none is added). The conditions are: HEAD's branch is
    `<type>/<slug>-<subtask>`; exactly one local `feature/epic/<slug>` matches it; and that branch's tip is an ancestor of
    HEAD.
  - **What the detection changes.** It changes only the test-only class and the UI selection: they are computed from that
    tip. Every other base-compared check keeps the merge-base with `origin/main`.
  - **The guard.** A narrowed pass of a detected subtask writes no push marker, so a branch mistaken for a subtask still
    needs a full gate before it can be pushed.
  - **What the owner decides.** Accept this, or keep the base as it is (then see "Re-plan triggers", last line).
- **O2. Multiple test-only modules, and KMP test sources.**
  - **Two test-only modules** (for example `domain/src/commonTest` and `data/src/commonTest`). The plan reads "the tests of
    that package or module" as the tests of each, a union, not the full gate.
  - **KMP test sources** (`commonTest`, `iosTest`, `androidHostTest`). They run Android lint too: the conservative reading of
    "android lint for Android test-only changes" (lint costs at most 4 s, L).
- **O3. Option B and the XCUITest flake rule.** `xcuitest-rules.md`, D6, says "No retries ... red is red", and
  `docs/epics/ios-ui-tests.md`, D6, explains why (retries "would hide real races"). D6 there is about re-running a test; a
  second tap inside a test is not that, but it has the same effect for this one behavior. If the owner chooses B, S1 writes
  the exception next to D6 for this test only, and the reviewer's rule-change signal will escalate it: that is expected.
- **O4. A product question that S1 does not answer.**
  - **What is not known.** A moving session updates the Activity whenever the shown distance or speed changes. Whether a
    real device loses a tap on Stop during such a redraw is not known. The simulator capture is the only evidence, and no
    test makes updates near a tap since #479.
  - **What the plan does.** It does not add such a test, because that would be a new scenario outside this epic.
  - **The proposal.** If the owner wants it answered, it becomes an owner entry of the queue after the epic (its question:
    whether to build a UI-test scenario with fixes that change the shown distance every second, and repeat the Stop tap
    there).
- **O5. Who runs S1's reproduction.**
  - **The orchestrator runs it,** in the main clone on S1's branch, through `scripts/heavy-run.sh`. It is a measurement, and
    the orchestrator writes no code.
  - **The worker is started only for option B's code.** Under A and C, S1's only commit is the `CI_FLAKES.md` update, written
    by the orchestrator within S1's `allowed_paths`, and reviewed and gated like any subtask.
  - **Why.** A worker's worktree starts with a cold DerivedData (about 40 GB of DerivedData folders exist per checkout path,
    report §2; the cold build is not measured), and a 3 h run is longer than a worker usually runs.
- **O6. How the 30-gate count is read.**
  - **What is counted.** Gate runs that ran the iOS UI step. A light gate does not run the suite, so it cannot show the
    failure; counting it would make the rule weaker.
  - **Where it starts.** From #479's merge, at 15 now (L).
  - **What restarts it.** Any occurrence: a failure, or under B a logged retry.
  - **Under this reading** the epic's own gates add to the count only when they run the iOS UI step (S1's gate under B, S3's,
    S5's, the whole-branch gate). The reproduction's runs are not gate runs and do not count (D3: "no extra gate runs for
    it").
- **O7. "Nothing else running" for the measurements (D11).**
  - **What the report found running at start (2026-12-05 17:47),** none of it started by the agent: the owner's Pixel_10
    emulator (emulator-5554), the booted iPhone 17 simulator, and a Gradle and a Kotlin daemon.
  - **The plan's reading.** No other gate, heavy run or worker test run while a measurement runs. The agent stops nothing it
    did not start. Each measurement lists the machine state (load averages, swap, what is running).
  - **If the owner wants the emulator and the simulator shut down** for the measurements, the owner says so at the review.
- **O8. Disjointness against subtasks in flight.** `spawning-subtasks.md` checks disjointness within a wave's ready set.
  This plan applies it against the subtasks in flight as well, so S3 and S5, S4 and S6, and S5 and S6 are never in flight
  together. That is the conservative reading, and it needs no extra `depends_on` (D1 limits `depends_on` to real needs).
- **O9. "Its PR description" for S3** (D5). A subtask has no PR. The attribution goes in S3's draft description
  (`~/agent-workspace/epics/gate-speed-and-live-activity-flake/keep-pr-body-S3.md`) and in the epic PR's "What changed".
- **O10. An iOS test-only diff still builds the test-only framework.** The package tests link SharedKit through the
  test-only XCFramework variant (the gate's step "KMP XCFramework (test-only variant)"). S4 skips only the production
  framework build, as D6 says.
- **O11. iOS UI-test sources (`iosApp/TrailMetricsUITests/**`) are in no rule of D6 and have no map entry in D7.** A diff
  that touches only them runs the full gate (S4) and the full suite (S5), as decided. Such diffs happen (#492 was one). If the
  owner wants them treated like `androidTest/**` (the UI suite only), that is a change of D6.
- **O12. Two mapped packages in one subtask** (for example Route and Tracking). The plan selects the union of their classes.
  A mapped package together with an unmapped path is a mixed diff: the full suite.
