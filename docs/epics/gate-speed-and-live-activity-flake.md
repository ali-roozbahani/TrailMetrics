# Epic: A faster gate, and the iOS Live Activity flake

- **Slug:** gate-speed-and-live-activity-flake
- **Integration branch:** feature/epic/gate-speed-and-live-activity-flake
- **Goal:** The local gate (`scripts/pre-push-check.sh`) costs less time on every run, and a green gate means what it means
  today. First, the iOS UI flake in `LiveActivityStopUITests` is reproduced within a fixed bound and handled as the owner
  chose at this plan's review: option C, not reproduced (S1). Then the gate stops paying for avoidable work: real sleeps in a self-test (S2), an
  unexplained ~55 s before the first iOS UI test (S3), full builds and UI suites for a diff that holds only test sources
  (S4), the full iOS UI suite for an epic subtask that touches one mapped feature (S5), and self-tests run one after another
  (S6, only if a parallel run is proven safe).
- **Out of scope:** everything listed under D9 (decided, and not in this epic); any change to CI (`.github/workflows/**`), to
  what runs on `main` or before an epic PR, or to the coverage floors; any product or test code change (S1's chosen option C
  needs none); any change to `BOARD.md` by a subtask (the orchestrator's board commit does
  that).
- **Approved by:** Ali Roozbahani, 2026-12-05 (with the changes of "The owner's review of 2026-12-05" below, made in this
  plan before its merge).
- **S1 option:** C (not reproduced; the record stays open), chosen by the owner at the review. A and B stay in the text as
  the options that were considered.
- **Status:** approved; the run is not started (it starts on the owner's "run the epic `gate-speed-and-live-activity-flake`").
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

## The owner's review of 2026-12-05

The owner reviewed this plan in PR #496 and decided the points below. Each is applied where it belongs in the plan.

- **R1. Approved:** Ali Roozbahani, 2026-12-05.
- **R2. S1 option: C** (not reproduced; the record stays open). S1's three `B only` `allowed_paths` entries are deleted. A
  and B stay in "S1: the options" as the options that were considered; C is marked chosen.
- **R3. O1 accepted as proposed:** the epic-subtask detection by branch name, with the narrowed pass writing no push
  marker. The re-plan trigger for "the owner does not accept O1" is not applicable and is removed.
- **R4. Open points.** O2, O6 and O8 are accepted as read in the plan. O7: the plan's reading stands (the agent stops
  nothing it did not start); the owner shuts down the Pixel_10 emulator and the iPhone 17 simulator himself before the run
  starts, and each measurement still lists the machine state. O4: not in this epic; the owner decides after the epic.
  O11: stays as decided (full gate, full suite).
- **R5. Rule lines.** S4's and S5's acceptance carries the exact old and new wording of every line they change in
  `CLAUDE.md` and in skill files, and what the rule-line check prints on it ("Rule lines S4 and S5 change").
- **R6. S1's reproduction in the main clone.** No branch is checked out in the main clone from the first iteration to the
  last; the orchestrator's other main-clone work waits; workers in their worktrees may write code meanwhile ("S1: the
  options", "Where it runs").

## S1: the options (the owner chose C at the review, R2)

**What every option starts with: the bounded reproduction.**

- **Method.** The whole iOS UI suite, not the class alone. All 10 failures happened inside the full suite, and the test alone
  passed 3 times on 2026-11-29 on a failing commit (`CI_FLAKES.md`).
- **Command.** One iteration is
  `scripts/heavy-run.sh scripts/ios-ui-tests.sh --sim-log ~/agent-workspace/epics/gate-speed-and-live-activity-flake/keep-s1-repro-<n>-simulator.log`,
  on S1's branch (the integration tip, which is `main` with nothing merged yet).
- **Where it runs.** In the main clone, by the orchestrator: it is a measurement and writes no code. A worker's worktree
  would start with a cold DerivedData (not measured), and the run takes hours (O5).
- **The main clone holds still for the whole reproduction (R6).** From the first iteration's start to the last
  iteration's end, nothing is checked out in the main clone: S1's branch stays checked out, no `git switch`, `checkout`,
  `merge`, `pull` or `commit` runs there, so the code under test is the same in every iteration. The orchestrator's other
  work in the main clone waits until the last iteration has ended: S2's gate (a gate waits for the heavy-run lock anyway),
  every `worktree.sh take`, review, gate and local merge of another subtask, and the creation of a subtask branch. Workers
  in their own worktrees (S2's, in wave 1) may write code and run their own tests meanwhile; their heavy runs wait for the
  lock like any other. The orchestrator checks it before the first iteration and after the last (`git -C <main clone>
  rev-parse HEAD` is the same, and `git status --porcelain` is empty), and writes both lines in `keep-run.log`.
- **The bound.** 12 iterations, or 2 h 45 min of wall time, whichever comes first (D: 12 × about 12.5 min, from the step's
  697 s median and the ~110 s before the first test, L). If the failure still happened at the old rate of about 30 %, 12 runs
  with no failure would have a probability of about 1.4 % (0.70^12, D). So a clean bound means the rate is lower, but
  it is not proof.
- **Each failure.** `ios-ui-tests.sh` keeps the capture when a run does not pass, and deletes it when it passes. The
  orchestrator reads it for the distance between the tap and the nearest earlier `Updating activity` line (the owner's
  measurement rule of 2026-12-04), and adds it as an occurrence in `CI_FLAKES.md`. Every iteration's result goes in the run
  record (`keep-run.log`, one `note` line each).
- **Done when.** The 12 iterations contain the record's 5 consecutive runs of the iOS UI suite when 5 of them pass in a row.

**Option A (considered, not chosen): the app-side fix is #479, shown with an old-code arm.**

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

**Option B (considered, not chosen): a test-side mitigation (tap again while Stop is still there).**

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

**Option C (chosen by the owner, R2): not reproduced (and the record stays open).**

- **What happens.** The reproduction runs on the integration tip. With no failure in the bound, S1 ends as "not reproduced".
  Its only commit is the `CI_FLAKES.md` update: the method, the 12 results, the wall time and the machine state, with the
  current 30-gate count. The record stays open, and the run goes on with S2.
- **If the bound does reproduce the failure under C,** S1 stops for the owner with the capture and its tap-to-update
  distance. That is new evidence, and the choice between A and B is the owner's to make again (S1's paths then change by a
  `chore(epic)` commit to this plan, approved by the owner). The run goes on with S2 to
  S6, none of which depends on S1.

**The recommendation was C, and the owner chose C (R2).**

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
  skills: [tm-testing]
  depends_on: []
  gate_with: []
  duties:
    - the reproduction stays inside its bound (12 iterations or 2 h 45 min) and keeps the capture of every failure
    - every iteration goes through scripts/heavy-run.sh; nothing it starts outlives the run (simulator log streams included)
    - nothing is checked out, merged or committed in the main clone from the first iteration to the last (R6)
  allowed_paths:
    - CI_FLAKES.md
  acceptance:
    - The reproduction ran by "S1: the options" (method, iterations, wall time, machine state written in CI_FLAKES.md and
      keep-run.log); every failure's capture is kept in the run record's directory and its tap-to-update distance is in
      CI_FLAKES.md.
    - The record's Done when - 5 consecutive local runs of the iOS UI suite - is shown, or S1 says that it is not.
    - Option C (R2) - with no failure in the bound, S1 ends as "not reproduced" and the record stays open; with a failure,
      S1 stops for the owner with the capture (option C, second bullet).
    - keep-run.log has the main clone's HEAD and an empty `git status --porcelain` before the first iteration and after the
      last, the same HEAD both times (R6).
    - No claim that the flake is fixed unless D3's 30-gate count (O6) is reached; the description states the count.
  tier2: none - option C changes no product or test code (CI_FLAKES.md only).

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
    - (O1, accepted, R3) an epic subtask is classified for test-only from the integration tip it was brought up to; every
      other base-compared check (Kover floors, Room schema, protected paths, iOS scope) keeps the merge-base with origin/main
    - every rule line it changes is changed exactly as "Rule lines S4 and S5 change" says, and no other (R5)
  allowed_paths:
    - scripts/classify-changes.sh              # protected (/scripts/classify-changes.sh)
    - scripts/classify-changes-fixtures/**     # protected (/scripts/classify-changes-fixtures/)
    - scripts/pre-push-check.sh                # protected (/scripts/pre-push-check.sh)
    - scripts/README.md
    - .claude/skills/tm-pr-workflow/gate-steps.md            # protected (/.claude/)
    - .claude/skills/epic-orchestration/subtask-merge.md     # protected (/.claude/); step 6's sentence on the base (O1)
    - .claude/skills/tm-testing/SKILL.md       # the sentence on which UI suites the gate runs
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
    - The epic-subtask detection of O1 (R3) - HEAD's branch is `<type>/<slug>-<subtask>`, exactly one local
      `feature/epic/<slug>` matches it and its tip is an ancestor of HEAD; only the test-only class is computed from that
      tip; a narrowed subtask pass is recorded in `.gate-passed-heads` but writes no push marker - with a gate self-test case
      for each condition that fails (no match, two matches, tip not an ancestor: the main-based classification) and for the
      missing push marker.
    - The docs sweep - gate-steps.md, CLAUDE.md's hard-rule line, tm-testing's sentence on the UI suites, subtask-merge.md
      step 6 and scripts/README.md say what the new class runs and skips - with the exact wording of "Rule lines S4 and S5
      change", S4 part; `scripts/check-skill-rule-changes.sh feature/epic/gate-speed-and-live-activity-flake HEAD` prints
      `none` on S4's diff.
  tier2: none - the gate's own behavior; nothing user-visible changes.

- id: S5
  title: iOS UI test selection by changed path for epic subtasks
  branch: chore/gate-speed-and-live-activity-flake-ui-selection
  skills: [tm-testing, epic-orchestration]
  depends_on: [S4]
  gate_with: []
  duties:
    - every rule line it changes is changed exactly as "Rule lines S4 and S5 change" says, and no other (R5)
    - the selection applies only to an epic subtask's gate (detected as O1 says, R3); an ordinary branch and the integration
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
    - .claude/skills/tm-testing/SKILL.md       # the sentence on which UI suites the gate runs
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
    - How the subtask-merge flow passes the selection is written in subtask-merge.md, step 6 - no argument to the gate (O1's
      detection, accepted, R3); the gate prints the selection and the paths behind it.
    - The docs sweep - CLAUDE.md's hard-rule line, gate-steps.md, tm-testing's sentence on the UI suites and subtask-merge.md
      step 6 - with the exact wording of "Rule lines S4 and S5 change", S5 part; `scripts/check-skill-rule-changes.sh
      feature/epic/gate-speed-and-live-activity-flake HEAD` prints `none` on S5's diff.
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

## Rule lines S4 and S5 change (part of S4's and S5's acceptance, R5)

The rule-line check (`subtask-merge.md`, step 4: `scripts/check-skill-rule-changes.sh feature/epic/<slug> HEAD`) lists every
removed or rewritten line of a skill file or a `CLAUDE.md` that holds a rule word (must, never, always, do not, don't,
required, forbidden, only, at most, at least) unless each of its rule sentences reappears unchanged. It treats the `only` of
`test-only` as a rule word.

**How the wording was fixed.** The edits below were drafted in a scratch worktree on this plan's commit, S4's edit first and
S5's on top, and the check was run on each:

- S4's draft (`HEAD~1..HEAD`): `none`.
- S5's draft on top of S4's: `none`.
- Both together against the base: `none`.

An earlier S5 draft that rewrote S4's sentence in `subtask-merge.md` was listed, because that sentence holds `test-only`. So
S5 appends its own sentence instead.

**The rule these lines carry.** `CLAUDE.md`'s hard rule is the sentence "Before any push, `scripts/pre-push-check.sh` must
pass locally. Unless ... it runs ...". Its rule word ("must") is on a line that neither subtask changes, and the rule it
states stays exactly as it is: the gate must pass before any push. What S4 and S5 change is the description of what the gate
runs, on lines that hold no rule word.

**Using the wording.** Each subtask uses the wording below. If its code names an option differently (`--test-scope`,
`--ui-select` are this plan's names), it may change that name only, and the check must still print `none` on its diff. A
line the check lists is a line this section does not name, which is a stop of the subtask (`subtask-merge.md`, step 4).

### S4 part

- **`CLAUDE.md`**, the hard-rule bullet, the line after "decides `light` (no changed file can affect the Android or iOS build
  or". The old line holds no rule word:

  ```diff
  -  tests: docs, skills, tooling scripts that no build step runs), it runs Gradle
  +  tests: docs, skills, tooling scripts that no build step runs) or `test-only` (every changed file is a test
  +  source: that package's or module's tests run, with SwiftLint, detekt, `koverVerify` and, for Kotlin tests,
  +  `lint`; `scripts/classify-changes.sh --test-scope` names the tests and the exceptions), it runs Gradle
  ```

- **`.claude/skills/tm-pr-workflow/gate-steps.md`**, first bullet. The old heading line holds no rule word, and the added lines
  follow "A skipped step is not a pass: ... why the rest did not." with no line removed:

  ```diff
  -- **`light` or full.** `scripts/classify-changes.sh` decides. `light` means no changed file can
  +- **`light`, `test-only` or full.** `scripts/classify-changes.sh` decides. `light` means no changed file can
  ```

  ```diff
     diff. A skipped step is not a pass: the PR's Tier 1 says which steps ran and why the rest did not.
  +  `test-only` (`scripts/classify-changes.sh --test-scope`: every changed file is a test source) runs the tests
  +  of that package or module, with SwiftLint, detekt, `koverVerify` and, for Kotlin tests, Android lint, and
  +  skips the production framework, the iOS build, `assembleDebug` and the UI suites. Its exceptions
  +  (`iosApp/Packages/TestSupport/**`, `shared-uitest/**`, `androidTest/**`, `androidApp/core-testing`) and the
  +  full gate for any other path or a mixed diff are in the classifier's header. An epic subtask is classified
  +  for `test-only` from the integration tip it was brought up to (`subtask-merge.md`, step 6), and its narrowed
  +  pass writes no push marker.
  ```

- **`.claude/skills/tm-testing/SKILL.md`**, the sentence "The UI tests of both platforms run in the local gate on this
  machine, ...". The old line holds no rule word:

  ```diff
  -this machine, the full suite of each platform a branch touches (`scripts/classify-changes.sh --ui-scope`:
  +this machine (none for a `test-only` diff, `scripts/classify-changes.sh --test-scope`), the full suite of each
  +platform a branch touches (`scripts/classify-changes.sh --ui-scope`:
  ```

- **`.claude/skills/epic-orchestration/subtask-merge.md`**, step 6. The line holds a rule word ("never from the exit code
  ..."). It changes only by one sentence appended after "since it builds iOS against the integrated shared layer.", so every
  old sentence reappears unchanged. The appended sentence:

  ```text
  The `test-only` class (`scripts/classify-changes.sh --test-scope`) is the one decision taken from the integration tip the subtask was brought up to (step 2), not from `main`: the gate finds that tip itself, from the subtask's branch name and the local `feature/epic/<slug>`, and a narrowed pass is recorded for step 7 but writes no push marker.
  ```

### S5 part (on top of S4's)

- **`CLAUDE.md`**, the hard-rule bullet, the line that starts "pinned simulator)." The old line holds no rule word:

  ```diff
  -  pinned simulator). CI's Android and iOS build and test jobs run on `main`, after the merge
  +  pinned simulator; on an epic subtask, the iOS classes its changed feature maps to, `--ui-select`). CI's Android and iOS build and test jobs run on `main`, after the merge
  ```

- **`.claude/skills/tm-pr-workflow/gate-steps.md`**: one new bullet before "- **`--static`.**". No line is removed:

  ```diff
  +- **iOS UI selection on an epic subtask.** On an epic subtask's gate (found as for `test-only`),
  +  `scripts/classify-changes.sh --ui-select` maps the changed paths to iOS UI-test classes: `iosApp/Packages/Route/**`
  +  the classes in `Route/`, `iosApp/Packages/Tracking/**` those in `Tracking/`, `iosApp/Packages/History/**` the two
  +  `Details*` classes, and `AccessibilityAuditUITests` and `LaunchUITests` in every selection. Any other path, and a
  +  diff that mixes a mapped and an unmapped path, runs the full suite; the Android suite is not narrowed. An ordinary
  +  branch and the integration branch run the full suite, and a narrowed pass writes no push marker.
  ```

- **`.claude/skills/tm-testing/SKILL.md`**, the line S4 wrote. It holds no rule word:

  ```diff
  -platform a branch touches (`scripts/classify-changes.sh --ui-scope`:
  +platform a branch touches, on an epic subtask only the iOS classes its feature maps to (`--ui-select`)
  +(`scripts/classify-changes.sh --ui-scope`:
  ```

- **`.claude/skills/epic-orchestration/subtask-merge.md`**, step 6, the same line as S4's. It holds rule words ("never",
  and `test-only`). It changes only by one sentence appended after S4's "... but writes no push marker.", so every old
  sentence reappears unchanged. The appended sentence:

  ```text
  The iOS UI selection (`scripts/classify-changes.sh --ui-select`) is taken from the same tip, in the same way; the orchestrator passes nothing to the gate, which prints the selection and the paths behind it.
  ```

`tm-testing`'s `xcuitest-rules.md` is no longer in S5's paths: none of its lines describes which classes the gate runs. The
`tm-testing` sentence above is the one that does.

## Waves

The wave rule of `spawning-subtasks.md` (ready, pairwise disjoint, at most 2 workers writing at a time, the plan's order of ids)
gives this schedule. The plan also reads disjointness as against the subtasks still in flight, not only within the ready set (O8).

- **Wave 1: S1 ∥ S2.** Disjoint: `CI_FLAKES.md` against `wait-for-checks*`. S1's reproduction holds the heavy-run lock and
  the main clone for up to 2 h 45 min (R6): S2's worker writes and tests in its worktree meanwhile, and S2's take, review,
  gate and merge wait until the last iteration has ended. That wait is not a failure.
- **Wave 2: S3 ∥ S4.** Disjoint: `ios-ui-tests.sh` against the classifier, the gate, `scripts/README.md`, two skill files and
  `CLAUDE.md`.
- **Wave 3: S5.** It needs S4 (`depends_on`). It also writes `ios-ui-tests.sh`, so it waits for S3 too.
- **Wave 4: S6.** It shares `pre-push-check.sh` and the classifier with S4 and S5, so it runs after them.

No subtask touches the shared layer or the app, but a subtask's gate classifies its diff against `main` (O1). Its expected scope:

- **S1 (option C):** light (`CI_FLAKES.md`).
- **S2:** light (a tooling script).
- **S3:** full, with the iOS UI suite (`ios-ui-tests.sh` is a gate-only heavy script with UI scope `ios`).
- **Every subtask merged after S3, and S4, S5 and S6 in any case:** full (the classifier and the gate are heavy scripts), with
  the iOS UI suite from S3 on.

Those are about 20 min each (1207 s both-scope, 1050 s iOS-scope medians, L). This is what S4 and S5 cannot change for the
epic's own subtasks, because their diffs are scripts, not tests or one feature (O1's detection, R3, does not change that: a
script diff is neither test-only nor mapped).

## Protected paths the subtasks touch

Checked with `scripts/check-protected-paths.sh --files` on 2026-12-05. Every protected entry is named exactly, or through the narrow
fixtures directory of one script. No `allowed_paths` entry opens a whole protected folder.

| Path | Protected by (CODEOWNERS) | Subtasks |
|---|---|---|
| `scripts/ios-ui-tests.sh` | `/scripts/ios-ui-tests.sh` | S3, S5 |
| `scripts/wait-for-checks.sh`, `scripts/wait-for-checks-fixtures/**` | the file, `/scripts/wait-for-checks-fixtures/` | S2 |
| `scripts/classify-changes.sh`, `scripts/classify-changes-fixtures/**` | the file, `/scripts/classify-changes-fixtures/` | S4, S5, S6 |
| `scripts/pre-push-check.sh` | `/scripts/pre-push-check.sh` | S4, S5, S6 |
| `scripts/checks/self-tests.sh` | `/scripts/checks/` | S6 |
| `.claude/skills/tm-pr-workflow/gate-steps.md` | `/.claude/` | S4, S5, S6 |
| `.claude/skills/epic-orchestration/subtask-merge.md` | `/.claude/` | S4, S5 |
| `CLAUDE.md` | `/CLAUDE.md` | S4, S5 |
| `docs/epics/gate-speed-and-live-activity-flake.md` | `/docs/epics/` | the plan PR; the board commit (Status) |

Not protected: `CI_FLAKES.md` (S1), `BOARD.md` (the board commit), `scripts/README.md` (S4, S5), and `tm-testing`'s
`SKILL.md` (S4, S5; the reference skills have ownerless CODEOWNERS lines, and the rule-line check still applies to them: "Rule
lines S4 and S5 change").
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
- **`LiveActivityStopUITests`** (both tests). Kept: option C (R2) changes no test.

## Re-plan triggers

- **S1 under C reproduces the failure on the integration tip:** S1 stops for the owner with the capture (see option C). The
  other subtasks go on.
- **S4 finds a test-source path that a production build reads** (for example a test resource that the Room schema check or
  an app build step uses): stop. The owner decides whether that path leaves the test-only rules.
- **S5 cannot run several UI-test classes in one `ios-ui-tests.sh` run without a change outside its paths** (the scheme or
  the test plan in `iosApp/TrailMetrics.xcodeproj`): stop and ask.
- **S6 finds the cause outside its `allowed_paths`** (another self-test shares the state): stop. The owner adds that path,
  or S6 ends without a gate change.
- ~~The owner does not accept O1~~: not applicable, the owner accepted O1 (R3).
- **A rule line that the check lists and "Rule lines S4 and S5 change" does not name** (S4 or S5): a stop of that subtask
  (`subtask-merge.md`, step 4); the owner decides the wording.

## Epic-level Tier 2 (on the integrated branch before merge to main)

- Nothing user-visible changes: the epic changes the gate, its scripts, their docs and `CI_FLAKES.md` (option C, R2, changes
  no product or test code).
- The automated proof is the fixtures and self-tests listed in each subtask, the measured before and after times, and the full
  gate of the whole branch (D10: always full before an epic PR, both UI suites).
- No human check. Each speed subtask's measurements are in its description and in the epic PR's "What changed", marked M or not
  measured.

## The epic's board commit (not a subtask)

The last commit of the integration branch (`tm-pr-workflow`, "Board", rule 5):

- **The record `flake-ios-ui-live-activity-background-stop-not-ended`** stays open: the owner chose option C, "not
  reproduced; the record stays open" (R2). The board commit leaves it unchanged, and `CI_FLAKES.md` holds S1's result with
  the 30-gate count at the end of the run (O6). Closing it is a later decision on that count (D3), not this epic's.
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
  - **Decided: accepted as proposed (R3).** S4 makes it and S5 uses it.
- **O2. Multiple test-only modules, and KMP test sources.** Accepted as read (R4).
  - **Two test-only modules** (for example `domain/src/commonTest` and `data/src/commonTest`). The plan reads "the tests of
    that package or module" as the tests of each, a union, not the full gate.
  - **KMP test sources** (`commonTest`, `iosTest`, `androidHostTest`). They run Android lint too: the conservative reading of
    "android lint for Android test-only changes" (lint costs at most 4 s, L).
- **O3. Option B and the XCUITest flake rule.** No longer applies: the owner chose C (R2). `xcuitest-rules.md`, D6, says "No retries ... red is red", and
  `docs/epics/ios-ui-tests.md`, D6, explains why (retries "would hide real races"). D6 there is about re-running a test; a
  second tap inside a test is not that, but it has the same effect for this one behavior. If the owner chooses B, S1 writes
  the exception next to D6 for this test only, and the reviewer's rule-change signal will escalate it: that is expected.
- **O4. A product question that S1 does not answer.** Not in this epic: the owner decides after the epic (R4). The run
  queues nothing for it.
  - **What is not known.** A moving session updates the Activity whenever the shown distance or speed changes. Whether a
    real device loses a tap on Stop during such a redraw is not known. The simulator capture is the only evidence, and no
    test makes updates near a tap since #479.
  - **What the plan does.** It does not add such a test, because that would be a new scenario outside this epic.
  - **What was proposed.** A UI-test scenario with fixes that change the shown distance every second, and the Stop tap
    repeated there. The owner takes this up after the epic, if at all.
- **O5. Who runs S1's reproduction.**
  - **The orchestrator runs it,** in the main clone on S1's branch, through `scripts/heavy-run.sh`. It is a measurement, and
    the orchestrator writes no code.
  - **No worker is started for S1** (option C, R2). Its only commit is the `CI_FLAKES.md` update, written by the
    orchestrator within S1's `allowed_paths` after the last iteration, and reviewed and gated like any subtask. The main
    clone holds still for the whole reproduction ("S1: the options", R6).
  - **Why.** A worker's worktree starts with a cold DerivedData (about 40 GB of DerivedData folders exist per checkout path,
    report §2; the cold build is not measured), and a 3 h run is longer than a worker usually runs.
- **O6. How the 30-gate count is read.** Accepted as read (R4).
  - **What is counted.** Gate runs that ran the iOS UI step. A light gate does not run the suite, so it cannot show the
    failure; counting it would make the rule weaker.
  - **Where it starts.** From #479's merge, at 15 now (L).
  - **What restarts it.** Any occurrence: a failure of this test.
  - **Under this reading** the epic's own gates add to the count only when they run the iOS UI step (S3's, S4's, S5's,
    S6's and the whole-branch gate: "Waves", the expected scope of each). The reproduction's runs are not gate runs and do not count (D3: "no extra gate runs for
    it").
- **O7. "Nothing else running" for the measurements (D11).** The reading stands (R4).
  - **What the report found running at start (2026-12-05 17:47),** none of it started by the agent: the owner's Pixel_10
    emulator (emulator-5554), the booted iPhone 17 simulator, and a Gradle and a Kotlin daemon.
  - **The plan's reading.** No other gate, heavy run or worker test run while a measurement runs. The agent stops nothing it
    did not start. Each measurement lists the machine state (load averages, swap, what is running).
  - **Decided (R4):** the owner shuts down the Pixel_10 emulator and the iPhone 17 simulator himself before the run starts.
    The agent still stops nothing it did not start, and each measurement still lists the machine state; one that finds
    either of them running says so in its machine-state line.
- **O8. Disjointness against subtasks in flight.** Accepted as read (R4). `spawning-subtasks.md` checks disjointness within a wave's ready set.
  This plan applies it against the subtasks in flight as well, so S3 and S5, S4 and S6, and S5 and S6 are never in flight
  together. That is the conservative reading, and it needs no extra `depends_on` (D1 limits `depends_on` to real needs).
- **O9. "Its PR description" for S3** (D5). A subtask has no PR. The attribution goes in S3's draft description
  (`~/agent-workspace/epics/gate-speed-and-live-activity-flake/keep-pr-body-S3.md`) and in the epic PR's "What changed".
- **O10. An iOS test-only diff still builds the test-only framework.** The package tests link SharedKit through the
  test-only XCFramework variant (the gate's step "KMP XCFramework (test-only variant)"). S4 skips only the production
  framework build, as D6 says.
- **O11. iOS UI-test sources (`iosApp/TrailMetricsUITests/**`) are in no rule of D6 and have no map entry in D7.** A diff
  that touches only them runs the full gate (S4) and the full suite (S5). Decided: it stays so (R4).
- **O12. Two mapped packages in one subtask** (for example Route and Tracking). The plan selects the union of their classes.
  A mapped package together with an unmapped path is a mixed diff: the full suite.
