# CI flakes

> **The two iOS UI-test jobs left CI** (`iOS 2a — build UI-test app` and `iOS 3 — run UI tests (after 2a)`, the
> jobs `ios-build-ui` and `ios-ui`). The merge date is that of the commit that removed them from
> `.github/workflows/ci.yml`: `git log -S ios-build-ui -- .github/workflows/ci.yml`. UI flakes are local from
> then on: the gate and the full run on `main` record them (`scripts/ui-flake.sh`, `pr-workflow`, "Flake log",
> "Local UI flakes"), and they are logged here with the job `local gate: ...` or `local main run: ...`. The
> entries below stay as they were; the CI jobs they name can no longer fail.

One entry per flake signature (job, step, test, first error line). Rules: `pr-workflow`,
"Flake log"; watching and re-running: `agent-loop`, section 6 (`watching-ci.md`).

Entry fields: Signature, Count, Status (`open` | `fixed (unverified)` | `fixed`), Occurrences (date,
run id, PR, whether a re-run fixed it), Notes; `escalated: flake-<slug>` once the board record
exists; for a fixed entry the Fix (`#<PR number>`) and Learned (one line, the full entry is in
`LEARNINGS.md`). A PR that fixes a flake sets `fixed (unverified)`, the status of a board record
until its Done when is shown (5 consecutive green runs of the job on `main` after the fix's merge
commit: a full run or the one-platform run of the job's platform counts; a run that skipped the job, light or of the
other platform, neither counts nor breaks the streak); `fixed` only once they are. A failure with the signature of a `fixed (unverified)` or
`fixed` entry reopens it to `open` and adds the occurrence. A failure of the kind "job not acquired by a
runner" (infra: no test or code involved) is counted and never escalated to a board record (`pr-workflow`,
"Flake log"). UI flakes of the local gate and of the full run on `main` are logged here too, with the job
`local gate: <platform> UI tests` or `local main run: <platform> UI tests` (`pr-workflow`, "Flake log",
"Local UI flakes").

> **Not a flake, not counted: the local main run of 2026-12-17** (`scripts/ui-flake.sh` id `20261217-130035-ios`, commit 5da09d68).
> The script reported the iOS UI tests as failed at 12:58:42Z and passed at 13:00:35Z. That was a false detection: the pass was
> the iOS Release smoke test's, another suite. Since #672 the script compares a run with runs of the same suite only.
> The failure was real and was never explained: the UI-test run hit its time limit after all 23 tests had passed (#672 read
> its log), and why it did not end in time is not known. It has no entry and adds to no count.

## ios-repeat-route-equal-request-lost

- Signature: job `local gate: iOS package tests`, step `iOS package tests`, test
  `RouteViewModelRepeatTests.test_sameRouteRequestedAgain_isShownAsANewOne`, first error line "failed - Condition not met within
  10.0 seconds" (`RouteViewModelRepeatTests.swift:106`)
- Count: 1
- Status: fixed (unverified)
- Fix: the PR of the queue entry `repeat-route-same-request-lost` (`RepeatedRoute` is equal only to itself)
- Learned: a `StateFlow` does not deliver a value equal to the last one it delivered, also when another value was there in between;
  `LEARNINGS.md`, "A StateFlow drops a request that equals the last one".
- Occurrences:
  - 2026-12-30, local gate on commit ebf0b798 (#759, which changes only the line width in that package; the gate runs before and
    after it on the same commit passed the test), re-run: no (a new gate run)
- Notes: a defect of the app and not of the test. Before the fix 1 of 300 runs of the test alone failed; after it 1500 of 1500 passed,
  and `RepeatRouteUseCaseTest` shows the lost request on the old code every time.

## android-ui-step-frozen-after-the-tests

- Signature: job `local gate: Android UI tests`, step `Run Android UI tests`, before any test, first error line
  "Configuration cache entry reused." (the script's pick, not an error: the step was killed at its limit of 720 s after
  `BUILD SUCCESSFUL` of the 64 tests, before the host-driven phases)
- Count: 1
- Status: open
- Occurrences:
  - 2026-12-30, local gate on commit ebf0b798 (#759; failed 01:07:45Z), re-run: no (a later gate run on the same commit passed the
    Android UI tests at 02:27:48Z; `scripts/ui-flake.sh` id `20261230-022748-android`).
- Notes: likely the terminal, not proven: the gate was started in a terminal, `scripts/run-limited.sh` runs a step in a background
  process group with the terminal as its input, and macOS stops such a group when it reads or configures the terminal (reproduced
  with `head -c1` and `stty echo`; which program did it in the gate is not known). The run that passed was started with
  `</dev/null`. The queue entry `run-limited-stops-in-terminal` is the fix. The script's id `20261210-111736-android` has the same
  line but another cause: it is logged under `android-ui-process-death-phase2-crashed`.

## ios-session-ended-notifier-removal-missed

- Signature: job `local gate: iOS package tests`, step `iOS package tests`, test
  `SessionEndedNotifierTests.test_start_twice_collectsOnce`, first error line "failed - Condition not met within 10.0 seconds"
  (`SessionEndedNotifierTests.swift:173`, the wait for the removal of the notification)
- Count: 1
- Status: fixed (unverified)
- Fix: #729 (a new watch of the state after each post)
- Learned: a collector of `currentState` can miss a state that is left at once, because a `StateFlow` keeps only its latest value.
- Occurrences:
  - 2026-12-25, local gate on commit 6c12ec45 (#727, which only adds a color; failed 11:28, the next gate run on the same commit
    passed), re-run: no (a new gate run)
- Notes: the failure itself was not reproduced (300 runs of the test on that commit passed), so the cause is read from the code. The
  same missing removal, for a session discarded while the notification is being added, is reproduced by a test that fails on the old
  code every time. The race in this class of 2026-12-01 (see `LiveActivityStopUITests` below) names no test, so it is not counted.

## tooling-cleaner-summary-only-sha-names

- Signature: job `Repo tooling — policy checks and script self-tests`, step `Script self-tests`,
  `scripts/dev/clean-agent-workspace.sh --self-test`, case "summary only: both runs leave the same files", first error line
  "FAIL summary only: both runs leave the same files"
- Count: 1
- Status: fixed (unverified)
- Fix: the PR of the queue entry `cleaner-self-test-sha-names` (the comparison replaces every SHA name with one placeholder)
- Learned: two scratch workspaces made by the same helper are two git repos, so their SHAs differ whenever their commits
  fall in other seconds; a case that compares them compares names that hold no meaning.
- Occurrences:
  - 2026-12-21, run 50860995346 (PR #692, head bf822649, android-ui-gate-keeps-device-log-from-start, which does not touch
    the cleaner), re-run: yes (the re-run of the failed job passed).
- Notes: the case came with #691 (entry 460). Locally it failed in 3 of 6 runs, and once in a `--static` of #692's branch,
  which passed on the next run of the same commit. A diff of the two listings showed only `local-reviews/<sha>/` names.

## ios-package-wait-until-cancel-expected-failure-recording-stall

- Signature: job `iOS build — lint, app build, package tests`, step `Run iOS package tests`, test
  `HistoryTests.WaitUntilCancellationTests test_waitUntil_cancelledTask_stopsPromptlyAndReportsTheUnmetCondition`, first error
  line "XCTAssertLessThan failed: ("30.141235625 seconds") is not less than ("10.0 seconds")"
- Count: 1
- Status: fixed (unverified)
- Fix: #517 (the test stops its clock when the matcher accepts the wait's "cancelled" issue, before XCTest records it; the
  10 s bound and `waitUntil` are unchanged)
- Learned: XCTest records an issue after its `XCTExpectFailure` matcher accepts it, and that recording once took 30 s on a
  CI runner; a test that times code which calls `XCTFail` stops its clock at the report, not after it (`LEARNINGS.md`, "A
  timed test that counted XCTest's recording of an issue")
- Occurrences:
  - 2026-12-06, run 47703345786 (push to `main`, merge of #515, head 85c97ec1), re-run: no (a run on `main` is never re-run).
    1 of 29 History tests, every other package and job green. The log shows "XCTExpectFailure: matcher accepted ... Wait
    cancelled before the condition was met" at 21:32:35.5718, 0.2 ms after the test started, and "Expected failure in ..."
    at 21:33:05.995; the wait itself had ended at once. The owner acknowledged the run
- Notes: in the green runs 47697999906 (#514) and 47689676326 (#512) the same recording took under 25 ms. #515 changed no
  Swift code. Reproduced locally by making the old matcher stall 11 s: the old test failed ("11.6840465 seconds" is not less
  than "10.0 seconds"), the fixed one passed; with `waitUntil` made to ignore its cancellation, the fixed test still failed
  ("Condition not met within 30.0 seconds"). Why the recording stalled on that runner is not known (a 30 s timeout inside
  XCTest, for example its call-stack symbolication, would fit the length, but the log does not show it).

## tooling-ios-ui-tests-stamp-silence-late-filter

- Signature: job `Repo tooling — policy checks and script self-tests`, step `Script self-tests`, test `scripts/ios-ui-tests.sh
  --self-test` (the iOS UI simulator log self-test), case "the first test and the silence before it are timed", first error line
  "FAIL first test or silence not timed: ios-ui-tests: [..] xcodebuild: first output" (no "output again after ... s without any"
  line before the first test)
- Count: 1
- Status: fixed (unverified)
- Fix: #514 (the case's producer starts its 0.4 s silence only once the filter has passed the line before it, and the silence
  regex accepts any number of seconds)
- Learned: a silence measured at a consumer that starts with its producer shrinks by the consumer's start delay; the producer
  waits for the consumer's output before the pause (`LEARNINGS.md`, "A pause timed at a filter that started late")
- Occurrences:
  - 2026-12-06, run 47691802985 (push to `main`, merge of #513, head c591334f), re-run: no (a run on `main` is never re-run). 1 of
    61 self-tests, every other job green. The filter stamped lines 1 to 6 at 19:30:48.889 and line 7 at 19:30:49.060 (0.171 s,
    under `STAMP_GAP=0.2`) although the producer slept 0.4 s between them. The owner acknowledged the run
- Notes: CI runs the tooling self-tests one after another (`scripts/checks/self-tests.sh --run tooling`), so the gate's parallel
  runner (#512) is not involved; #513 moved this self-test to third place, after the local review hook's self-test, whose
  background jobs end within 1.5 s, 18 s before the failing case. Reproduced locally by starting the filter 0.3 s late: the old
  case failed 3 of 3, the fixed one passed 3 of 3.

## tooling-gate-parallel-self-test-double-start

- Signature: job `Repo tooling — policy checks and script self-tests`, step `Script self-tests`, test `scripts/pre-push-check.sh
  --self-test`, case "parallel self-tests: all three ran once and the group prints its one summary line" (section 2a), first error
  line "FAIL: parallel self-tests, a passing group: rc 0, output ... 3 passed ..., events start pass-1 ... start pass-2 ... start
  pass-2 ..." (four starts for three self-tests, `pass-2` twice)
- Count: 4
- Status: fixed (unverified)
- Fix: #512 (the split of the self-tests among the workers is fixed before they start, so nothing is claimed)
- Learned: a shared claim that the record shows taken twice, although `mkdir` is atomic, was removed instead of explained
  (`LEARNINGS.md`, "The gate's self-test workers: a claim taken twice, removed instead of explained")
- Occurrences:
  - 2026-12-06, run 47646580127 (PR #499, head `24cbbbda`; skill text only, no script change), re-run: yes, fixed it (attempt 2
    green)
  - 2026-12-06, run 47655560431 (PR #503, head `d33bfceb`; a workflow, board and flake-log change, no script change), re-run: yes,
    fixed it (attempt 2 green). The same case failed the same way: events `start pass-1`, `start pass-2`, `start pass-2`, `end pass-1`,
    `end pass-2`, `end pass-2`, `start pass-3`, `end pass-3` (four starts, `pass-2` twice), the summary line "3 passed"
  - 2026-12-06, run 47662116154 (push to `main`, merge of #505, head 9ffc1f6e), re-run: no (a run on `main` is never re-run). The
    same case failed the same way (four starts, `pass-2` twice, "3 passed"); 1 of 60 self-tests, nothing else failed. The tree was
    from before #507, so the log has no claim record. The next push run of `main` (#506, 093f9924) was green. The owner acknowledged
    the run
  - 2026-12-06, run 47680419198 (push to `main`, merge of #509, head 7c0edb65), re-run: no (a run on `main` is never re-run). The
    same case failed the same way (four starts, `pass-2` twice, "3 passed"); 1 of 61 self-tests, every other job green. The first
    occurrence with the claim record: `claim 0 (pass-1) worker 0 pid 68771 at 1s`, `claim 1 (pass-2) worker 1 pid 68772 at 1s`,
    `claim 1 (pass-2) worker 2 pid 68775 at 1s`, `claim 2 (pass-3) worker 0 pid 68771 at 2s`: two workers claimed index 1. The
    owner acknowledged the run
- Notes: the case was added by S6 of #497 with the parallel runner (`gate_run_self_tests`); it passed in the CI of #497 and #498
  and in every local run. The runner claims a self-test with an atomic `mkdir "$state/claim-$i"`, so a double start is not explained
  yet. Not reproduced locally (a harness of the runner under CPU load: macOS bash 3.2, 300 runs; bash 5.3, 500 runs; always 3
  starts). Owner decision of 2026-12-06: no diagnostic change at count 1 (the queue entry `gate-parallel-self-test-double-run` was
  dropped); if it happens again (count 2), the handling of that occurrence adds the diagnostic (which worker claimed each index,
  printed on failure) as an owner entry.
  Count 2 (2026-12-06): per the owner decision above, the diagnostic is in place (the owner queue entry
  `gate-parallel-self-test-claim-diagnostic`; the owner asked for its edit of `scripts/pre-push-check.sh`): the case's failure message
  ends with `claims <record>`, one line per claimed index with its worker number and pid
  (`TM_GATE_SELF_TEST_CLAIMS`), so the next occurrence shows which workers claimed the self-test that ran twice.
  Count 3 (2026-12-06): escalated to a board record (Order 46), deleted by #512 at count 4.
  Count 4 (2026-12-06): the claim record shows two workers claiming the same index although `mkdir` is atomic. Owner decision:
  do not look for the cause; remove the shared claim. #512 fixes the split before the workers start (worker w runs positions
  w, w+jobs, ...); the board record is deleted and the entry is `fixed (unverified)` until 5 consecutive tooling-job runs on
  `main` after its merge are green.

## ios-ui-route-map-press-lost

- Signature: job `iOS 3 — run UI tests (after 2a)` (formerly `iOS — run UI tests`), step `Run iOS UI
  tests`, tests `RouteGenerateTwiceUITests.test_generateTwice_requestsDirectionsOnce` and
  `RouteGenerateThenResetUITests.test_resetWhileGenerating_leavesACleanScreen`, first error line
  "Generate button not enabled after 3 waypoints" (since the helper change: "map press 1 of 3 did
  not add a waypoint: count 0, expected 1")
- Count: 3
- Status: fixed
- Fix: #169 (the two failing tests, and `TrackingFinishTwiceUITests`, add their waypoints through the probe's seam; one test,
  `RouteMapLongPressUITests`, keeps the real long press)
- Learned: a test that needs a real map long press only to set up waypoints inherits a lost press on a loaded runner as its own
  failure; the setup now goes through a seam, and the press has one test of its own. Why the press was lost was never shown;
  see `LEARNINGS.md`, "Route UI tests: a real map long press as setup failed three times on CI".
- Occurrences:
  - 2026-10-17, run 39049148407 (push to `main`, merge of #161), re-run: no
  - 2026-10-17, run 39074545852 (push to `main`), re-run: no
  - 2026-10-18, run 39137921296 (push to `main`, merge of #167), re-run: no
- Notes: moved from the board record `ios-ui-route-generate-twice-failed-on-main`. All three occurrences came before #169 was
  merged (2026-10-18T17:40Z; the third run started 14:52Z). Verified as `fixed` on 2026-12-03: no failure of these tests on CI
  after #169 until the iOS UI jobs left CI (#309, 2026-11-16), and none in the 184 local iOS UI runs since 2026-11-16 (158 gate,
  26 full runs on `main`, `scripts/ui-flake.sh` history), `RouteMapLongPressUITests` included. The investigation was this entry's
  board record, deleted when the entry was set `fixed`; it is in the history of `BOARD.md`.

## ios-ui-details-launch-timeout

- Signature: job `iOS 3 — run UI tests (after 2a)`, step `Run iOS UI tests`, first Details test
  `DetailsDeleteTwiceUITests.test_deleteConfirmedTwice_deletesOnce`, first error line "Failed to
  launch" / "Timed out while launching application via Xcode" (73.5 s and 80.9 s) in
  `XCUIApplication+Scenario.swift`; in one run `DetailsFailedDeleteUITests` also failed to launch
  ("Failed to get background assertion for target app", 43.0 s)
- Count: 7
- Status: fixed
- Fix: no fix identified; not reproduced in 184 local runs since 2026-11-16
- Occurrences:
  - 2026-10-20, run 39425719146 (push to `main`, merge of #177), re-run: no
  - 2026-10-24, run 40122507751 (push to `main`, merge of #219), re-run: no. Same signature:
    `DetailsDeleteTwiceUITests` "Failed to launch" (73.1 s), then `DetailsFailedDeleteUITests`
    "Failed to get background assertion for target app" (7.3 s). Later pushes to `main` ran green
    with the UI tests unchanged
  - 2026-10-20, a pull request without iOS, data or test changes, run id not recorded (not in the
    last 200 `ci.yml` runs as a failure), re-run: unknown
  - 2026-11-11, run 43035083679 (PR #254, head `2ecfefc`; scripts and CI wiring, no iOS change),
    re-run: yes, fixed it (attempt 2 green). Same signature: `DetailsDeleteTwiceUITests` "Failed
    to launch" (73.2 s), then `DetailsFailedDeleteUITests` "Failed to get background assertion
    for target app"
  - 2026-11-11, run 43059387065 (PR #256, head `0043a74`; scripts, CODEOWNERS and a skill line,
    no iOS change), re-run: yes, fixed it (attempt 2 green). Same signature:
    `DetailsDeleteTwiceUITests` "Failed to launch" (64.6 s); `DetailsFailedDeleteUITests` passed
  - 2026-11-12, run 43204374961 (PR #266, head `218ee91`; iOS package code, no UI-test change), re-run:
    yes, fixed it (attempt 2 green). Same signature: `DetailsDeleteTwiceUITests` "Failed to launch"
    (84.6 s), then `DetailsFailedDeleteUITests` "Failed to get background assertion for target app"
  - 2026-11-15, run 43738508036 (push to `main`, merge of #301; Android code and tests only, no iOS
    change), re-run: no (pushes to `main` are never re-run). Same signature:
    `DetailsDeleteTwiceUITests` "Failed to launch" / "Timed out while launching application via
    Xcode" (129.3 s); `DetailsFailedDeleteUITests` passed
- Notes: no test body ran and the Route tests passed. Runner image, Xcode and simulator matched
  seven green runs; the automation-session setup in the first test of green runs took 5.9 to 56.4 s
  against a limit of about 60 s. Reading: a launch stall on the runner, about 80% sure, not proven.
  The step now boots the simulator with `simctl bootstatus -b` and prefixes every `xcodebuild` line
  with a UTC time. No retry and no longer timeout (D6). Moved from the board record
  `ios-ui-launch-timeout-on-ci`. Every occurrence was on CI's macOS runner. Verified as `fixed` on 2026-12-03: no launch failure of
  a Details test in the 184 local iOS UI runs since the iOS UI jobs left CI (#309, 2026-11-16; 158 gate, 26 full runs on `main`).
  One local launch error was seen in that time, not this signature and not a failed test: in the gate on 269d346f (2026-12-01),
  the launch of `RouteGenerateTwiceUITests` failed with "Mach error -308 - (ipc/mig) server died", the test runner restarted
  ("Restarting after unexpected exit") and went on with the next class; that gate's iOS UI step was then ended at its time limit, so
  the run has no final result for that test. The investigation was this entry's board record, deleted when the
  entry was set `fixed`; it is in the history of `BOARD.md`.

## ios-ui-details-delete-button-not-found

- Signature: job `iOS 3 — run UI tests (after 2a)`, step `Run iOS UI tests`, test
  `DetailsDeleteTwiceUITests.test_deleteConfirmedTwice_deletesOnce`, first error line "XCTAssertTrue
  failed - Details delete button not found (first)" (`DetailsDeleteTwiceUITests.swift`, after the 10
  s wait for `details.deleteButton`)
- Count: 1
- Status: open
- Occurrences:
  - 2026-10-22, run 39829868547 (PR #207, head 15873e8), re-run: yes (attempt 2 green)
- Notes: the test ran 121.4 s; the same test class also failed at launch on 2026-10-20
  (`ios-ui-details-launch-timeout`), a different first error line, so a separate entry; a link
  between them is not shown.

## classify-changes-usage-error-fixture

- Signature: local gate step "change classification self-test", `scripts/classify-changes.sh
  --self-test`, fixture `usage-error`, first error line "missing: usage error" (22 of 23 fixtures
  passed)
- Count: 1
- Status: open
- Occurrences:
  - date and run id not recorded (a local gate run on the branch of #180 before any push), PR #180,
    re-run: yes (the next gate run passed)
- Notes: it passed on a clean `main`, and 30 consecutive reruns on the branch's clean tree did not
  reproduce it; the cause is unknown. Moved from the board record
  `classify-changes-self-test-failed-once`.

## ios-ui-details-failed-delete-row-not-found

- Signature: job `iOS 3 — run UI tests (after 2a)`, step `Run iOS UI tests`, test
  `DetailsFailedDeleteUITests.test_failedDelete_showsErrorAndKeepsDetails`, first error line
  "XCTAssertTrue failed - Seeded activity row not found" (`DetailsFailedDeleteUITests.swift:26`,
  after 82.6 s)
- Count: 2
- Status: open
- Occurrences:
  - 2026-10-22, run 39767445121 (push to `main`, head 39b6f40), re-run: no
  - 2026-12-25, local gate on commit b40b76a3, #733 (failed 17:24Z), re-run: no. The next gate run on the same commit failed on
    `ios-ui-repeat-route-tap-lost`, the one after it, after a restart of the Mac, passed.
- Notes: the same test passed in run 39425719146 (22.9 s) and in the pushes after this one (for
  example 74ef637); `iosApp/TrailMetricsUITests` and `iosApp/Packages/History` did not change
  between 39b6f40 and 74ef637. The 82.6 s is the launch stall of `ios-ui-details-launch-timeout`
  or a slow first screen; not shown which.
  The occurrence of 2026-12-25 took 19.0 s, and its launch did not stall: the History tab was tapped 7.5 s after the start, and the
  view hierarchy saved at the failure still has the Route tab selected. It is a lost tap, as in `ios-ui-a11y-audit-history-tab-tap-lost`,
  `ios-ui-a11y-audit-empty-history-tab-tap-lost` and `ios-ui-repeat-route-tap-lost`. Why taps are lost is not known; since the PR that
  logged this, a failed run's kept simulator log shows for every tap whether it reached the app (`scripts/ios-ui-tests.sh`, `SIM_LOG_PREDICATE`).

## ios-tracking-finish-failed-save-wait

- Signature: job `iOS 2b — lint, app build, package tests`, step `Run iOS package tests`, test
  `TrackingViewModelFinishTests.test_onFinishClicked_afterFailedSave_savesAgain`, first error line
  "failed - Condition not met within 2.0 seconds" (`TrackingViewModelFinishTests.swift:43`)
- Count: 1
- Status: fixed (12 consecutive green runs of the job on `main` from #264's merge commit f331c3b7, runs 43198557928 to
  43413404630, 2026-11-12 to 11-13; counted 2026-12-03)
- Fix: #264 (default `waitUntil` timeout 10 s)
- Learned: a fixed 2 s default bound in a shared wait helper fails on a loaded runner; see `LEARNINGS.md`, "Swift test wait helper: a 2 s default bound failed three times on CI".
- Occurrences:
  - 2026-10-20, run 39459833673 (push to `main`, head fe41afd), re-run: no
- Notes: the test took 16.1 s on this run. `iosApp/Packages/Tracking` did not change between
  fe41afd and efc4e7f, and run 39497155083 (efc4e7f) was green. The wait in the test is a fixed 2.0 s
  on a loaded runner; the test was rewritten by #209 since, so the line may be gone.

## android-package-debug-incremental-failure

- Signature: job `Android build — lint, Detekt, tests, coverage, debug build, Room export` (named `Android —
  Lint, Detekt, Tests, Build` when the occurrences below ran, then `Android 2 — Lint, Detekt, Tests, Build`),
  step `Build`, task
  `:androidApp:app:packageDebug`, first error line "A failure occurred while executing
  com.android.build.gradle.tasks.PackageAndroidArtifact$IncrementalSplitterRunnable" (24 s, no cause
  line in the log until occurrence 4, whose cause line is "java.lang.OutOfMemoryError: Java heap space")
- Count: 4
- Status: fixed: after the merge of #529 (c2e3a905), the job ran green in the push runs of `main` 47869445091 (#531),
  47873263695 (#532), 47879776352 (#533), 47895825920 (#535) and 47898019011 (#536), 5 in a row, and in every run since that
  ran it (the job of each push run since 47841029038, read with `gh run view`, 2026-12-08). A failure with this signature
  reopens the entry.
- Escalated to a `BOARD.md` record at count 3; the owner closed the record on 2026-12-08, the entry being `fixed`.
- Fix: #529 (the Android build job sets its own daemon heaps, `-Xmx4g` for the Gradle daemon and `-Xmx2g` for the
  Kotlin daemon, in `$GRADLE_USER_HOME/gradle.properties`; the repository's `gradle.properties` keeps `-Xmx2048m`)
- Learned: the APK packaging (zipflinger) needs more heap than the 2 GB daemon left on the CI runner after lint,
  detekt and the tests ran in the same daemon; a cause line appears only with `--stacktrace` (full entry: `LEARNINGS.md`).
- Occurrences:
  - 2026-10-21, run 39606497367 (push to `main`, head 90a0f7d), re-run: no
  - 2026-11-10, run 42835745551 (push to `main`, merge of #246, head 79fb11b), re-run: no
  - 2026-11-15, run 43707938041 (push to `main`, merge of #296, head 31b71dd), re-run: no (never on `main`; the owner acknowledged the run)
  - 2026-12-07, run 47828867527 (push to `main`, merge of #527, head a60d6cad), re-run: no (the owner acknowledged the
    run, `scripts/main-ci-status.sh --ack 47828867527`)
- Notes: class infra (runner or restored Gradle cache), not shown. `androidApp` and the Gradle files
  did not change between 90a0f7d and 184beba, and run 39598565016 (184beba) was green.
  Occurrence 2: the build failed in 15 s with the same first error line and no cause line in the log.
  #246 changed no `androidApp/app` file (only `androidApp/feature-tracking`, a skill doc and
  `BOARD.md`), and the previous run on `main` (42828048444, #245) was green.
  Occurrence 3: the build failed in 21 s with the same first error line and no cause line. Unlike the
  first two, the merge changed `androidApp/app` and `data` main sources (`MainActivity.kt`,
  `TrackingService.kt`, a new `StopTrackingAuthorization.kt`), and the failure came in `assembleDebug`
  after `lint`, `detekt` and the tests had built in the same job. The PR's own CI run of the same tree
  was green. "Same first error line, no cause line" does not show the class: it stays unproven that all
  three are one cause (see the board record for what to capture on the next one).
  Capture: since the PR that added the steps `Record the build state before assembleDebug` and `Upload the build
  diagnostics` (2026-12-06), `Build` runs with `--stacktrace --info`; the next occurrence leaves its cause in the job log
  and in the artifact `android-build-diagnostics`.
  Occurrence 4: the capture named the cause. `Build` failed in 23 s at `:androidApp:app:packageDebug` with the same first
  error line, followed by "Caused by: java.lang.OutOfMemoryError: Java heap space" at
  `com.android.zipflinger.NoCopyByteArrayOutputStream.<init>` (`Compressor.deflate`, `BytesSource.build`): the APK
  packaging ran out of the Gradle daemon's heap, `-Xmx2048m` from the repository's `gradle.properties` (nothing in
  `ci.yml` overrode it). #527 changed no Android file (scripts, hooks, skills, `LEARNINGS.md`), and the previous push
  run, 47814780356 (#526), was full and green: the class is infra (the runner's heap), not a defect of the merge.

## ios-route-pending-events-wait

- Signature: job `iOS 2b — lint, app build, package tests`, step `Run iOS package tests`, test
  `RouteViewModelPendingEventsTests.test_eventAfterConsumerCancelled_isDeliveredOnceToNextStreamOnly`,
  first error line "failed - Condition not met within 2.0 seconds" (`RouteViewModelPendingEventsTests.swift`,
  the last `waitUntil` of the test; two assertion failures follow from it)
- Count: 1
- Status: fixed (12 consecutive green runs of the job on `main` from #264's merge commit f331c3b7, runs 43198557928 to
  43413404630, 2026-11-12 to 11-13; counted 2026-12-03)
- Fix: #264 (default `waitUntil` timeout 10 s)
- Learned: same cause and fix as `ios-tracking-finish-failed-save-wait`; see `LEARNINGS.md`, "Swift test wait helper: a 2 s default bound failed three times on CI".
- Occurrences:
  - 2026-11-10, run 42813382887 (push to `main`, merge of #240), re-run: no
- Notes: the test ran 29.9 s; the other 42 Route tests and the History and Tracking packages passed in
  the same run. The Swift sources are those of run 42812119886 (#239, green): the diff from 43be50a to
  267e720 is `BOARD.md` only. Cause class: the wait is `waitUntil`'s default fixed 2.0 s bound on a loaded
  runner, with the same first error line and cause as `ios-tracking-finish-failed-save-wait` (another test
  and package) and the former board record of the Tracking Finish test (deleted by the fix), which named only that test. Why the runner was slow is not shown.

## ios-route-draft-read-wait

- Signature: job `iOS 2b — lint, app build, package tests`, step `Run iOS package tests`, test
  `RouteViewModelDraftTests.test_failingRead_startsEmptyPlanWithoutErrorAndKeepsStoredRow`, first
  error line "failed - Condition not met within 2.0 seconds"
- Count: 2
- Status: open
- Occurrences:
  - 2026-11-12, run 43123250071 (push to `main`, merge of #262), re-run: no. The test took 14.3 s.
    "Condition not met within 2.0 seconds"
  - 2026-11-12, run 43204374961 (PR #266, head `218ee91`; no Route change), re-run: yes, fixed it
    (attempt 2 green). After #264 (default `waitUntil` timeout 10 s): "Condition not met within 10.0
    seconds" at `RouteViewModelDraftTests.swift`, the test took 33.1 s
- Notes: the merge of #262 changed scripts and skills, no Swift source; the same fixed 2.0 s default
  bound as `ios-route-pending-events-wait` and `ios-tracking-finish-failed-save-wait`.
  Reopened by the second occurrence: #264 set it to `fixed`, and the 10 s bound did not hold. The
  runner stalled for more than 10 s inside this test, so the bound alone is not the cause; the wait
  it fails on is not shown. `ios-tracking-finish-failed-save-wait` and `ios-route-pending-events-wait`
  stay `fixed` until they fail again.

## ios-2a-job-not-acquired

One entry for the class "a macOS job is not acquired by a runner" (the slug names the first job it was seen on); the count is per
run, and the jobs it hit are counted below.

- Signature: job `iOS 2a — build UI-test app`, `iOS 2b — lint, app build, package tests` or `iOS 3 — run UI tests (after 2a)`, no
  step ran (the job has no steps), first error line "The job was not acquired by Runner of type hosted even after multiple attempts"
  (check-run annotation; with "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue
  times."). `iOS — all stages` then failed, and a job that needs the lost one was skipped or abandoned
- Count: 36 (runs). By job: `iOS 2a` 2, `iOS 2b` 1, `iOS 3` 1, `iOS build — lint, app build, package tests` 33 (the current name of the first two jobs' merged job)
- Status: open
- Occurrences:
  - 2026-11-12, run 43287492527 (push to `main`, merge of #270), job `iOS 2a`, re-run: no (a run on `main` is
    never re-run). The job waited 15 minutes (19:11:00 to 19:26:01) with no runner and was
    cancelled by GitHub; `iOS — all stages` failed with "ios-build-ui result is abandoned" and `iOS 3` was skipped
  - 2026-11-13, run 43459951394 (push to `main`, merge of #281), job `iOS 3`, re-run: no. The job waited 15 minutes (16:14:54
    to 16:29:55) and was cancelled; `iOS 2a` and `iOS 2b` of the run passed (so the app and the UI-test products were built)
  - 2026-11-13, run 43461639786 (push to `main`, merge of #282), jobs `iOS 2a` and `iOS 2b`, re-run: no. Both waited 15 minutes
    (16:20:01 to 16:35:02) and were cancelled; `iOS 3` was skipped
  - 2026-11-16, run 43905250000 (push to `main`, merge of #317), job `iOS build — lint, app build, package tests`, re-run: no. The job
    waited 15 minutes (16:14:25 to 16:29:25) and was cancelled with no step run (0 steps); the check-run annotation says "The job was
    not acquired by Runner of type hosted even after multiple attempts"; `iOS — all stages` failed with "ios-build result is abandoned".
    Android and tooling passed. The owner told the agent to acknowledge the run after reading the annotation
  - 2026-11-16, run 43919159264 (push to `main`, merge of #319), job `iOS build — lint, app build, package tests`, re-run: no. The job
    waited 15 minutes (17:30:59 to 17:46:00) and was cancelled with no step run; the check-run annotation says "The job was not
    acquired by Runner of type hosted even after multiple attempts"; `iOS — all stages` failed with "ios-build result is abandoned".
    The same run's Android job failed too, for another reason (`robolectric-artifact-download-failed`)
  - 2026-11-17, run 44110090873 (push to `main`, merge of #332), job `iOS build — lint, app build, package tests`, re-run: no. The job
    waited 15 minutes (15:04:26Z to 15:19:27Z) and was cancelled with no step run; the check-run annotation says "The job was not
    acquired by Runner of type hosted even after multiple attempts"; `iOS — all stages` failed with "ios-build result is abandoned".
    Android and tooling passed. The owner acknowledged the run after reading the report
  - 2026-11-30, run 46394517953 (pull_request, #434), job `iOS build — lint, app build, package tests`, re-run: yes, the re-run
    fixed it. The job waited 15 minutes (09:51:46Z to 10:06:46Z) and was cancelled with no step run and no runner; the check-run
    annotation says "The job was not acquired by Runner of type hosted even after multiple attempts"; `iOS — all stages` failed.
    Android and tooling passed; #434 changed Android code only
  - 2026-11-30, run 46446715126 (pull_request, #443), job `iOS build — lint, app build, package tests`, re-run: yes, the re-run
    fixed it. The job waited 15 minutes (15:08:00Z to 15:23:01Z) and was cancelled with no step run and no runner; the check-run
    annotation says "The job was not acquired by Runner of type hosted even after multiple attempts"; `iOS — all stages` failed.
    Android and tooling passed; #443 deleted an Android resource file only
  - 2026-11-30, run 46452931152 (push to `main`, merge of #443), job `iOS build — lint, app build, package tests`, re-run: no. The
    job waited 15 minutes (15:40:08Z to 15:55:09Z) and was cancelled with no step run; the check-run annotation says "The job was not
    acquired by Runner of type hosted even after multiple attempts"; `iOS — all stages` failed. Android and tooling passed. The next
    push run of `main` (46454538122, merge of #444) was green with the iOS job and holds the commit. The owner acknowledged the run
    after reading the report
  - 2026-11-30, run 46477500368 (push to `main`, merge of #445), job `iOS build — lint, app build, package tests`, re-run: no. The
    job waited 15 minutes (17:49:12Z to 18:04:13Z) and was cancelled with no step run; the check-run annotation says "The job was not
    acquired by Runner of type hosted even after multiple attempts"; `iOS — all stages` failed. Android and tooling passed; #445
    changed no iOS file. The full UI run on `main` at the same commit (246162d7, `scripts/main-ui-run.sh`) was green on both
    platforms. The owner acknowledged the run after reading the report
  - 2026-11-30, run 46482025187 (push to `main`, merge of #446), job `iOS build — lint, app build, package tests`, re-run: no. The
    job waited 15 minutes (18:14:13Z to 18:29:13Z) and was cancelled with no step run; the check-run annotation says "The job was not
    acquired by Runner of type hosted even after multiple attempts"; `iOS — all stages` failed. Android and tooling passed; #446
    changed `scripts/queue/queue.sh` and skill text only. The owner acknowledged it (with the next run, by `--ack 46483625596`)
  - 2026-11-30, run 46483625596 (push to `main`, merge of #447), job `iOS build — lint, app build, package tests`, re-run: no. The
    job waited 15 minutes (18:23:00Z to 18:38:01Z) and was cancelled with no step run; the same annotation; `iOS — all stages`
    failed. Android and tooling passed; #447 changed `CI_FLAKES.md` only. The owner acknowledged the run after reading the report
  - 2026-11-30, run 46507918684 (pull_request, #450), job `iOS build — lint, app build, package tests`, re-run: yes, twice (the
    agent's one re-run, then the owner's), each failed the same way. Attempt 1 waited 15 minutes (20:36:31Z to 20:51:32Z), attempt 2
    (20:53:32Z to 21:08:32Z) and attempt 3 (21:19:59Z to 21:34:59Z) too; each was
    cancelled with no step run, and each check-run annotation says "The job was not acquired by Runner of type hosted even after
    multiple attempts"; `iOS — all stages` failed with "ios-build result is abandoned". Android and tooling passed; #450 deleted
    three unused Swift color constants, and the local gate's iOS build, package tests and UI tests passed on the same SHA. The
    second failure of the SHA stopped the run for the owner (`agent-loop`, section 6), and the third kept it stopped
  - 2026-12-01, run 46667099497 (push to `main`, merge of #465), job `iOS build — lint, app build, package tests`, re-run: no.
    The job waited 15 minutes (14:25:03Z to 14:40:03Z) and was cancelled with no step run and no runner; the check-run
    annotation says "The job was not acquired by Runner of type hosted even after multiple attempts"; `iOS — all stages`
    failed with "ios-build result is abandoned". Android and tooling passed. The full UI run on `main` at the same commit
    3da24d49 was green (Android pass, iOS pass, 14:47:26Z), so the agent acknowledged the run itself
    (`scripts/main-ci-status.sh --ack 46667099497`, `pr-workflow`, "Before starting").
  - 2026-12-03, run 47140364447 (push to `main`, merge of #475), job `iOS build — lint, app build, package tests`, re-run: no.
    The job waited 15 minutes (15:35:32Z to 15:50:32Z) and was cancelled with no step run; the check-run annotation says "The job
    was not acquired by Runner of type hosted even after multiple attempts"; `iOS — all stages` failed with "ios-build result is
    abandoned". Android and tooling passed. The next push run of `main`, 47143491665 (merge of #476, c32e9a13, which contains
    8efb08b8), was green with its macOS job acquired, so no `workflow_dispatch` run was needed; the run was acknowledged
    (`scripts/main-ci-status.sh --ack 47140364447`) on the owner's decision of 2026-12-03 to ack it once that run was green.
  - 2026-12-07, run 47836510602 (push to `main`, merge of #528, 65db9450), job `iOS build — lint, app build, package tests`, re-run:
    no. The job waited 15 minutes (13:59:02Z to 14:14:03Z) and was cancelled with no step run; the check-run annotation says "The
    job was not acquired by Runner of type hosted even after multiple attempts", with the macOS arm64 capacity notice; `iOS — all
    stages` failed. Android and tooling passed. The next push run of `main`, 47841029038 (merge of #529, c2e3a905, which contains
    65db9450), was `success full` with its macOS job acquired, so the agent acknowledged the run itself
    (`scripts/main-ci-status.sh --ack 47836510602`, `pr-workflow`, "Before starting"; the owner's plan of 2026-12-07 named it).
  - 2026-12-07, run 47895825920 (push to `main`, merge of #535, 25887ad5), job `iOS build — lint, app build, package tests`, re-run:
    no. The job waited 15 minutes (18:53:00Z to 19:08:02Z) and was cancelled with no step run; the annotation says "The job was not acquired by Runner of type hosted even after
    multiple attempts", with the macOS arm64 capacity notice; `iOS — all stages` failed ("ios-build result is abandoned"). Android
    and tooling passed (#535 changed Android files only). The next push run of `main`, 47898019011 (merge of #536, fb329d27, which
    contains 25887ad5), was `success full`, so the agent acknowledged the run itself (`scripts/main-ci-status.sh --ack 47895825920`).
  - 2026-12-07, run 47914341045 (push to `main`, merge of #537, 1333409d), job `iOS build — lint, app build, package tests`, re-run:
    no. The job waited 15 minutes (20:41:56Z to 20:56:57Z) and was cancelled with no step run; the annotation says "The job was not
    acquired by Runner of type hosted even after multiple attempts", with the macOS arm64 capacity notice; `iOS — all stages`
    failed. Android and tooling passed (#537 changed Android code only). The next push run of `main`, 47919957378 (merge of #538,
    559cc2d9, which contains 1333409d), was `success full`, so the agent acknowledged the run itself
    (`scripts/main-ci-status.sh --ack 47914341045`).
  - 2026-12-08, run 48102209212 (push to `main`, merge of #556, 2139de56), job `iOS build — lint, app build, package tests`, re-run:
    no. The job waited 15 minutes (16:08:54Z to 16:23:55Z) and was cancelled with no step run; the annotation says "The job was not
    acquired by Runner of type hosted even after multiple attempts", with the macOS arm64 capacity notice; `iOS — all stages`
    failed. Android and tooling passed.
  - 2026-12-08, run 48111681486 (push to `main`, merge of #557, 73d71494, which contains 2139de56), the same job and the same lines,
    re-run: no; it waited 16:54:25Z to 17:09:25Z. No later full push run was green, so the agent ran the full UI run of `main` on
    73d71494 (`scripts/main-ui-run.sh --run`: Android pass, iOS pass, green) and, with that, acknowledged both runs itself
    (`scripts/main-ci-status.sh --ack 48111681486`).
  - 2026-12-08, run 48127314442 (push to `main`, merge of #558, 60e9baaa), the same job and the same lines, re-run: no; it waited
    18:12:12Z to 18:27:13Z. Android and tooling passed. The full UI run of `main` on 15a6082c, which contains 60e9baaa
    (`scripts/main-ui-run.sh --auto`: Android pass, iOS pass with the Release smoke test) was green, so the agent acknowledged the
    run itself (`scripts/main-ci-status.sh --ack 48127314442`).
  - 2026-12-08, run 48144622236 (push to `main`, merge of #562, 63186dc0), the same job and the same lines, re-run: no; it waited
    19:39:31Z to 19:54:31Z. Android and tooling passed. The full UI run of `main` on 63186dc0 itself (`scripts/main-ui-run.sh
    --auto`: Android pass, iOS pass with the Release smoke test) was green, so the agent acknowledged the run itself
    (`scripts/main-ci-status.sh --ack 48144622236`).
  - 2026-12-09, run 48374386557 (push to `main`, merge of #577, b2265974), the same job and the same lines (0 steps), re-run: no;
    it waited 18:29:24Z to 18:44:25Z. Android and tooling passed. The full UI run of `main` on b2265974 itself
    (`scripts/main-ui-run.sh --auto`: Android pass, iOS pass with the Release smoke test) was green, so the agent acknowledged the
    run itself (`scripts/main-ci-status.sh --ack 48374386557`). The owner's dispatch run of the PR's head (same tree), run
    48369734424, had passed `iOS build` before the merge.
  - 2026-12-09, run 48407897576 (push to `main`, merge of #580, 7cda1287), the same job and the same lines (0 steps), re-run: no;
    it waited 21:20:13Z to 21:35:14Z. Android and tooling passed. The full UI run of `main` on 7cda1287 itself
    (`scripts/main-ui-run.sh --run`: Android pass, iOS pass with the Release smoke test) was green, so the agent acknowledged the
    run itself (`scripts/main-ci-status.sh --ack 48407897576`).
  - 2026-12-17, run 50046713789 (push to `main`, merge of #654, 5da09d68), the same job and the same lines (0 steps), re-run: no;
    it waited 11:54:10Z to 12:09:10Z. Android and tooling passed; #654 changed no iOS code. The full UI run of `main` on 5da09d68
    (`scripts/main-ui-run.sh --run`) passed the Android suite and all 23 iOS UI tests, but its iOS step was cut by
    `IOS_UI_LIMIT` during teardown, three seconds after the last test, so the run is red and could not acknowledge this one. The
    owner acknowledged it as a runner shortage (`scripts/main-ci-status.sh --ack 50046713789`).
  - 2026-12-23, run 51222490422 (push to `main`, merge of #704, 500f7d4c), the same job and the same lines (0 steps), re-run: no;
    it waited 01:52:19Z to 02:07:20Z. Android and tooling passed. The full UI run of `main` on 500f7d4c itself
    (`scripts/main-ui-run.sh --auto`: Android pass, iOS pass with the Release smoke test) was green, so the agent acknowledged the
    run itself (`scripts/main-ci-status.sh --ack 51222490422`).
  - 2026-12-23, run 51239182906 (push to `main`, merge of #707, 757afb2c), the same job and the same lines (0 steps), re-run: no;
    it waited 03:36:39Z to 03:51:40Z. Tooling passed; #707 changed iOS UI-test support only, so no Android job ran. The full UI run
    of `main` on 757afb2c itself (`scripts/main-ui-run.sh --auto`: Android pass, iOS pass with the Release smoke test) was green, so
    the agent acknowledged the run itself (`scripts/main-ci-status.sh --ack 51239182906`).
  - 2026-12-24, run 51599429329 (push to `main`, merge of #719, 952ae834), the same job and the same lines (0 steps), re-run: no;
    it waited 13:57:02Z to 14:12:03Z. Android and tooling passed. The full UI run of `main` on 952ae834 itself
    (`scripts/main-ui-run.sh --auto`: Android pass, iOS pass with the Release smoke test) was green, so the agent acknowledged the
    run itself (`scripts/main-ci-status.sh --ack 51599429329`).
  - 2026-12-24, run 51622135830 (push to `main`, merge of #723, 17e59443), the same job and the same lines (0 steps), re-run: no;
    it waited 16:12:19Z to 16:27:20Z. Android and tooling passed. The full UI run of `main` on 83f1094a, which contains 17e59443
    (`scripts/main-ui-run.sh --auto`: Android pass, iOS pass with the Release smoke test), was green, so the agent acknowledged
    the run itself (`scripts/main-ci-status.sh --ack 51622135830`).
  - 2026-12-25, run 51776028364 (push to `main`, merge of #727, 51d3718d), the same job and the same lines (0 steps), re-run: no;
    it waited 11:13:18Z to 11:28:18Z. Android and tooling passed. The full UI run of `main` on 51d3718d itself
    (`scripts/main-ui-run.sh --auto`: Android pass, iOS pass with the Release smoke test) was green, so the agent acknowledged the
    run itself (`scripts/main-ci-status.sh --ack 51776028364`).
  - 2026-12-25, run 51787502706 (push to `main`, merge of #729, 630b9288), the same job and the same lines (0 steps), re-run: no;
    it waited 12:48:26Z to 13:03:27Z. Tooling passed; #729 changed iOS code only, so no Android job ran. The full UI run of `main` on
    630b9288 itself (`scripts/main-ui-run.sh --auto`: Android pass, iOS pass with the Release smoke test) was green, so the agent
    acknowledged the run itself (`scripts/main-ci-status.sh --ack 51787502706`).
  - 2026-12-27, run 52153235811, attempt 1 (epic PR #736, ad5fa40b), the same job and the same lines (0 steps), re-run: yes, green;
    it waited 18:34:36Z to 18:49:36Z. Android and tooling passed.
  - 2026-12-27, run 52169122761 (push to `main`, merge of #736, 6f8ed648), the same job and the same lines (0 steps), re-run: no;
    it waited 20:46:44Z to 21:01:45Z. Android and tooling passed. The full UI run of `main` on 6f8ed648 itself
    (`scripts/main-ui-run.sh --run`: iOS pass with the Release smoke test; the UI suites of both platforms had passed in the
    gate of ad5fa40b on the same files and were not run again) was green, so the agent acknowledged the run itself
    (`scripts/main-ci-status.sh --ack 52169122761`).
  - 2026-12-28, run 52228492625 (push to `main`, merge of #747, ec92d3a9), the same job and the same lines (0 steps), re-run: no;
    it waited 05:02:56Z to 05:17:56Z. Tooling passed; Android was not due (an iOS-only diff). The next push run of `main`,
    52230510617 (merge of #748, 2de33cec, which contains ec92d3a9), was `success full`, so the agent acknowledged the run itself
    (`scripts/main-ci-status.sh --ack 52228492625`).
  - 2026-12-28, run 52258901420 (push to `main`, merge of #752, 91b37e41), the same job and the same lines (0 steps), re-run: no;
    it waited 08:42:00Z to 08:57:01Z. Tooling passed; Android was not due (an iOS-only diff). The full UI run of `main` on 91b37e41
    itself (`scripts/main-ui-run.sh --run`: Android and the iOS Release smoke test pass; the iOS UI suite had passed in the gate of
    01787959 on the same files and was not run again) was green, so the agent acknowledged the run itself
    (`scripts/main-ci-status.sh --ack 52258901420`).
  - 2026-12-28, run 52289565657 (push to `main`, merge of #754, 41ce5c4a), the same job and the same lines (0 steps), re-run: no;
    it waited 11:54:58Z to 12:09:59Z. Tooling and Android passed. The full UI run of `main` on 41ce5c4a itself
    (`scripts/main-ui-run.sh --run`: the iOS Release smoke test passes; both UI suites had passed in the gate of 5c07ac53 on the
    same files and were not run again) was green, so the agent acknowledged the run itself
    (`scripts/main-ci-status.sh --ack 52289565657`).
- Notes: class infra (macOS runner capacity), not the diff: in each run the other jobs passed (Android and tooling, and in the first
  run `iOS 2b`, which builds the app on the same runner label), and the changes were a UI test (#270, which that run never built or
  ran), scripts and lists (#281) and Markdown (#282). All three are pushes to `main`, which are never re-run. The owner decides on
  pinning the macOS label when the count shows a pattern (a workflow change the owner merges); this kind of
  failure is counted and never escalated to a board record.

## ios-ui-probe-refresh-timeout

- Signature: job `iOS 3 — run UI tests (after 2a)`, step `Run iOS UI tests`, tests
  `RouteGenerateThenResetUITests.test_resetWhileGenerating_leavesACleanScreen`,
  `RouteGenerateTwiceUITests.test_generateTwice_requestsDirectionsOnce`,
  `RouteMapLongPressUITests.test_longPress_addsAWaypoint`,
  `StartWaitsForRestoreUITests.test_startIsNotOfferedWhileTheStoredSessionIsRead_andIsOfferedAfter` and
  `TrackingFinishTwiceUITests.test_finishTwice_savesOneActivity`, first error line "failed - Probe
  did not refresh within 10 s (still not read yet: tap Refresh)" (`UITestProbe.swift`)
- Count: 2
- Status: open
- Occurrences:
  - 2026-11-12, run 43213470138 (PR #267, head `f5d0d3b`; a new UI test and a scenario in
    `shared-uitest`), re-run: yes, fixed it (attempt 2 green). The four tests failed one after the
    other after 128.7, 49.1, 42.8 and 34.8 s; the four tests before them (Details, Launch and the
    new `RestoredSessionOfferUITests`) passed
  - 2026-11-13, run 43471164004 (push to `main`, the merge of #284, head `fe46290`; a change to `.claude/settings.json` only), re-run:
    no (a run on `main` is never re-run; the owner acknowledged the red run and classified it as this entry). Five tests failed one
    after the other after 114.9, 38.6, 38.0, 36.9 and 43.9 s; the four tests before them (Details, Launch and
    `RestoredSessionOfferUITests`) passed. The first one stalled 77.7 s in XCTest's "Wait for com.apple.springboard to idle" at 9.2 s
- Notes: every test that reads the probe after the first failure failed the same way, so the
  runner or simulator was probably stuck, not four tests. The same eight tests passed in one local
  run on the same head. The signature differs from `ios-ui-route-map-press-lost` (a map press) and
  `ios-ui-details-launch-timeout` (a launch).
  Cause class `ui-test-idle-stall` (see the Notes of `ios-ui-details-failed-delete-error-alert-not-shown`): the 77.7 s stall of the second occurrence was in the simulator's SpringBoard, not our app.

## ios-ui-details-failed-delete-error-alert-not-shown

- Signature: job `iOS 3 — run UI tests (after 2a)`, step `Run iOS UI tests`, test
  `DetailsFailedDeleteUITests.test_failedDelete_showsErrorAndKeepsDetails`, first error line
  "XCTAssertTrue failed - Error alert not shown" (the assertion on the error alert in
  `DetailsFailedDeleteUITests.swift`, after 87.1 s)
- Count: 2
- Status: open
- Occurrences:
  - 2026-11-12, run 43318989709 (PR #273, head `9922b1a`; a change to `scripts/queue/queue.sh` and
    `queue.md` only), re-run: yes, fixed it (attempt 2 green). The test before it
    (`DetailsDeleteTwiceUITests`, 43.2 s) and the seven after it passed
  - 2026-11-13, run 43431312123 (push to `main`, the merge of #280, head `c318851`; a change to scripts and skills only), re-run:
    no (the owner acknowledged the red run and classified it as this entry). The test took 84.0 s; the other eight tests passed;
    the stall was 18 s plus 33 s of "Wait for <app> to idle" around the tap on Delete
- Notes: the test took 87.1 s; the same test class passed in the re-run and in the later runs of #274 and
  #272. Not shown whether the alert never appeared or the run was slow: the signature differs from
  `ios-ui-details-failed-delete-row-not-found` (the seeded row assertion) and from the launch stalls of
  `ios-ui-details-launch-timeout`, which fail before a test body runs.
  Cause class `ui-test-idle-stall`, trigger unknown: three failures on two signatures (this one twice, `ios-ui-restored-session-offer-not-offered` once) took 87.1, 84.0 and 84.1 s on different tests, and each holds one long stall inside XCTest's own "Wait for <app> to idle" step before the test's last 10 s wait: 49 s, 18 s plus 33 s, and exactly 60.0 s. Every wait in the UI tests is 10 s and the CI step sets no per-test allowance (the gate's 90 s is not set in ci.yml), so no wait or timeout of about 80 s explains it; the 60.0 s looks like XCTest's own app-idle wait giving up. What keeps the app busy is not shown. No retry and no longer wait was added.
  Measurement (2026-12-08, for the owner's decision on the UI-test variant): the local runs show no stall. In the 54 local
  gate iOS UI runs kept from 2026-12-05 to 2026-12-08 (21,217 "Wait for ... to idle" steps of XCTest, each timed to the next
  step; the method and its output are in the PR that added this note), no idle wait took 5 s or more: the longest were
  2.34 s in `DetailsFailedDeleteUITests`, 2.00 s in `DetailsDeleteTwiceUITests`, 1.50 s in `RestoredSessionOfferUITests` and
  3.13 s for SpringBoard (`SessionEndedNotificationUITests`). So no timer, animation or spinner was found that keeps these
  screens from idling locally, and the UI-test variant was not changed. The 18 to 60 s stalls were seen only on CI's macOS
  runner, in the job `iOS 3`, which was removed; that the runner (its load or its simulator) caused them is a hypothesis, since
  no CI job runs the UI tests now. The owner closed the board record on that basis (2026-12-08). A local idle stall of 18 s
  or more is logged in this file as an occurrence of the entry whose test stalled, and reopens the question (the cause shown
  from the run's UI hierarchy or a sample of the app, then the variant changed as the owner decided). The entry stays open.
  A fourth failure, run 43471164004 (`ios-ui-probe-refresh-timeout`, second occurrence), had a stall of 77.7 s in XCTest's "Wait for com.apple.springboard to idle" at 9.2 s of its first failed test: the simulator's SpringBoard, not our app, was not idle. So the cause class covers the simulator or runner as well as the app.

## ios-ui-restored-session-offer-not-offered

- Signature: job `iOS 3 — run UI tests (after 2a)`, step `Run iOS UI tests`, test
  `RestoredSessionOfferUITests.test_storedPausedSession_isOfferedAtLaunchAsTheTrackingScreen`, first error line "XCTAssertTrue
  failed - The restored session was not offered: no Resume" (`RestoredSessionOfferUITests.swift`, after the 10 s wait for the
  Resume button, 84.1 s into the test)
- Count: 1
- Status: open
- Occurrences:
  - 2026-11-13, run 43451417675 (PR #281, head `e2c725f`; a change to the self-test lists, the classifier and its fixtures),
    re-run: yes, fixed it (attempt 2 green). The other eight tests passed; the stall was exactly 60.0 s of "Wait for <app> to
    idle" at the start of the test (after 4.3 s)
- Notes: the test passed in the same run's attempt 2 and in earlier runs (about 9 to 10 s).
  Cause class `ui-test-idle-stall`, trigger unknown: the stall here was exactly 60.0 s inside XCTest's "Wait for <app> to
  idle" step at the start of the test, before its last 10 s wait. The measurements of all three failures, why no wait or
  timeout of about 80 s explains them, and what is not shown are in the Notes of
  `ios-ui-details-failed-delete-error-alert-not-shown` (that signature occurred twice, this one once).

## ios-2a-artifact-upload-enotfound

- Signature: job `iOS 2a — build UI-test app`, step `Upload UI-test products` (the upload of the artifact
  `ios-ui-test-products.zip`), no test, first error line "Unable to make request: ENOTFOUND" (a DNS failure
  on the runner, 16 s after the upload began; the build and the product archive had succeeded)
- Count: 1
- Status: open
- Occurrences:
  - 2026-11-14, run 43645412328 (PR #292, head `d4a887f8`; a change to two tooling scripts and a skill file, which no
    iOS step reads), re-run: yes, fixed it (attempt 2 green, `iOS 3` then ran)
- Notes: infrastructure (class c): the runner could not resolve a GitHub endpoint; nothing in the diff runs in that
  step. Kept as an entry so a second occurrence is counted (`pr-workflow`, "Flake log").

## ios-history-failed-delete-wait

- Signature: job `iOS 2b — lint, app build, package tests`, step `Run iOS package tests`, test
  `HistoryViewModelFailureTests.test_onDeleteActivity_failedDelete_keepsSnapshotAndShowsError`, first error line
  "failed - Condition not met within 10.0 seconds" (`HistoryViewModelFailureTests.swift`, the `waitUntil` for
  `errorMessage` in that test)
- Count: 1
- Status: open
- Occurrences:
  - 2026-11-15, run 43657525654 (PR #294, head `57668c2`; classifier and skill text, no Swift or shared change),
    job 132639305562, re-run: yes, fixed it (attempt 2 green). The test took 44.3 s; its wait began at 00:29:39.9 and
    failed at 00:30:10.3, 30.4 s of wall time for a 10 s deadline
- Notes: class runner stall, same family as `ios-route-draft-read-wait` (a 10 s bound that did not hold). The failing
  line cannot depend on the snapshot deletion of #289: with the failing repository `onDeleteActivity` sets
  `errorMessage` in its `catch` and returns before `snapshotFileDeleter` is called, and the fake's
  `__deleteActivity` throws at once under a lock, with no suspension. The same process was stalled elsewhere: the
  trivial `DetailsViewModelTests.test_init_loadsActivityById` passed in 47.0 s (12.7 s between two log lines) and the
  trivial `DetailsViewModelFailureTests.test_onDeleteConfirmed_failedDelete_keepsSnapshotShowsErrorAndStaysOpen`
  logged 3.0 s for 0.155 s of test, while the other 19 History tests took 0.001 to 0.3 s. A wait that outlives its
  own deadline by 20 s means the main-actor poll loop did not run, which is the process or the machine, not the
  condition. Why the runner stalled is not shown. Run locally on the unchanged `main` 893ac055 (`xcodebuild test
  -only-testing` this test, `-test-iterations 300`, iPhone 17 simulator): 300 of 300 passed, 13 to 15 ms each.

## robolectric-artifact-download-failed

- Signature: job `Android build — lint, Detekt, tests, coverage, debug build, Room export`, step `Run unit tests`, every Robolectric
  test of the run, first error line "java.lang.AssertionError at MavenArtifactFetcher", caused by
  `java.io.IOException at HttpURLConnection` (Robolectric could not download its Android framework jar)
- Count: 5
- Status: fixed (unverified) by #569: `fixed` once 5 consecutive green runs of the Android job on `main` follow its merge commit
  (a `success full` or `success android-only` run counts). Before #569: open (reopened 2026-12-06 by run 47652241564, the push run
  of #501's merge; before that `fixed (unverified)`, reopened
  2026-12-05 by run 47523582476, and `fixed` from #402: 12 consecutive green runs of the job on `main` from 9bde0792, runs
  45990606300 to 46092408220, 2026-11-27 to 11-28)
- Escalated to a `BOARD.md` record at count 3 (again at count 5); the record was removed by the PR of the fix below.
- Fix: #402 (the Android job caches Robolectric's downloaded jars; no retry), then #501 (the cache key also names the SDK levels the
  tests' `@Config(sdk = [...])` use, with the version's older entries as restore keys, so a newly used level is fetched once and saved),
  then #569 (the jars are restored by prefix only and saved, also when the job failed, under a key ending in a hash of the jars
  present, only when that set changed: a level fetched once stays cached even if its run failed)
- Learned: Robolectric fetched its 190 MB Android framework jar from the network in every CI run, so any network hiccup failed
  every Robolectric test; see `LEARNINGS.md`, "Robolectric downloaded its Android framework jar in every CI run". A cache whose
  key does not name everything it holds never takes in what a later run adds, because an exact hit does not save; see
  `LEARNINGS.md`, "A cache key that did not name the SDK levels kept them out of the cache".
- Occurrences:
  - 2026-11-16, run 43919159264 (push to `main`, merge of #319, a skills-only change), re-run: no (a run on `main` is never re-run).
    138 tests failed in 4 test tasks (`:data:testAndroidHostTest` 71 of 133, and the `testDebugUnitTest` tasks of `feature-history` and
    `app`), 138 of 138 with this error line; no other failure in the log (no compile, lint or detekt error, no assertion on a value).
    The PR's own run of the same head passed
  - 2026-11-18, run 44214500058 (push to `main`, merge of #338, a test-only change), re-run: no. 71 of 133 tests of
    `:data:testAndroidHostTest` and 28 of 42 of `:androidApp:app:testDebugUnitTest` failed, each with the error line
    "java.lang.AssertionError at MavenArtifactFetcher" and `Caused by: java.io.IOException at HttpURLConnection`; the first 20
    failures read are all of that kind (no compile, lint or Detekt error, no assertion on a value). The PR's own run of the same
    head passed. The owner acknowledged the run
  - 2026-11-27, run 45980234652 (push to `main`, merge of #400, a `data` and test change), re-run: no. 145 tests failed in three
    test tasks (`:data:testAndroidHostTest` 84 of 161, `:androidApp:app:testDebugUnitTest` 40 of 57, and 21 of 54 in a third
    task), each read failure with the error line "java.lang.AssertionError at MavenArtifactFetcher" and `Caused by:
    java.io.IOException at HttpURLConnection`. The PR's own run of the same head passed. The owner acknowledged the run
  - 2026-12-05, run 47523582476 (pull_request, the epic PR #490, head 757073aa), re-run: yes, then cancelled with the whole run
    when a fix of the same run's iOS failure (a defect, not this flake) was decided. 13 of 24 runs of `:androidApp:core-ui:testDebugUnitTest`
    failed, every one a `MetricTextsTest` run on Robolectric SDK 26, 27 or 28 (`@Config(sdk = [26, 35])` and the API 26/27 and 28+ cases),
    each with "java.lang.AssertionError at MavenArtifactFetcher" and `Caused by: java.io.IOException at HttpURLConnection`; every SDK 35 run
    passed. The cache step had an exact hit on `robolectric-Linux-4.14`, which holds no jar for SDK 26 to 28, so those jars are fetched in
    every run and an exact hit never saves them (the cache's key is the Robolectric version only)
- Notes: class infra (network from the runner to the artifact repository), not the diff. Nothing is changed for it now (owner decision
  of 2026-11-16: no caching or retry fix at count 1); a recurrence is handled by the normal flake rules.
  At count 3 the owner decided (2026-11-27) to fix it instead of escalating it to a `BOARD.md` record: the Android job of `ci.yml`
  caches Robolectric's downloaded jars (`~/.m2/repository/org/robolectric/android-all-instrumented`, keyed on the Robolectric
  version), no retry, in #402. Reopened at count 4 (escalated to a `BOARD.md` record, deleted by #501): the key did not name the
  SDK levels, so the levels 26 to 28 that #490 added were fetched in every run. It becomes `fixed` after 5 consecutive green runs of
  the job on `main` after #501's merge.
  - 2026-12-06, run 47652241564 (push to `main`, merge of #501, head 83d7a154), re-run: no (a run on `main` is never re-run). 13
    of 24 tests of `:androidApp:core-ui:testDebugUnitTest` failed (`MetricTextsTest` at SDK 26 and 28), each with the error line
    "java.lang.AssertionError at MavenArtifactFetcher" and `Caused by: java.io.IOException at HttpURLConnection`; no other failure
    in the log. The cache step missed the new key `robolectric-Linux-4.14-sdk-26-27-28-35` and restored `robolectric-Linux-4.14`
    (SDK 35 only), as #501 expected for its first run, so SDK 26, 27 and 28 had to be fetched once, and that fetch failed. The job
    failed, so `actions/cache` saved nothing and the next run fetches them again. The owner acknowledged the run

## ios-package-tests-history-silent-stall

- Signature: job `iOS build — lint, app build, package tests`, step `Run iOS package tests`, package `History`, an
  `xcodebuild test` that prints nothing after its build until the run is cancelled; first (and only) error line "The
  operation was canceled."
- Count: 1
- Status: open
- Occurrences:
  - 2026-11-21, run 44888237639 (push to `main`, merge of #364, head 51a006ff, created 09:09:36Z, cancelled 09:23:15Z after
    13 min 51 s), re-run: no (a cancelled run is not re-run; see `scripts/main-ci-status.sh`, `MAIN_UNVERIFIED`)
- Notes: the History package printed nothing for 4 min 56 s after its build; the same step took 2 min 10 s in total on
  `cecc7ab9` (run 44606256468) and a package takes 116 to 287 s in the slowest run measured (run 44759530381). The cancel is
  stamped 09:23:15Z (10:23:15 Berlin). Who cancelled it is not known: the owner did not cancel it in the GitHub UI; he stopped
  two background shells of the previous agent session when he restarted Claude Code at that time. The harness's own list of
  background shells is not in the transcript, so which two were stopped is inferred: the only background command of that
  hour was a full UI run on `main` (`scripts/main-ui-run.sh --auto`, started 09:10:55Z, finished 09:16:59Z, before the cancel)
  and the only command that waited was a `grep`/`sleep` loop on its log; the session's other commands in that hour were
  read-only (`gh run view`, `gh api` GET, `main-ci-status.sh`). Nothing in them, in the scripts they start (`main-ui-run.sh`, `android-ui-tests.sh`,
  `ios-ui-tests.sh`, `ui-flake.sh`, `run-limited.sh`, `heavy-run.sh`) or in the repository's scripts that cancel a run
  (`scripts/cancel-head-ci.sh`, which only an agent session runs against an open PR's head) calls `gh run cancel` or the cancel
  endpoint, and `ci.yml` has `cancel-in-progress` only for pull requests: a push run of `main` is never superseded. So the
  cancel source is unknown, not the agent's tooling (class infra or an external cancel, not shown). The stall itself is a silent
  `xcodebuild test`; the iOS steps now have step limits and each package its own (`ci.yml`), so a stall fails by itself with the
  step and package named.

## ios-ui-a11y-audit-details-screen-not-shown

- Signature: job `local gate: iOS UI tests`, step `Run iOS UI tests`, test
  `AccessibilityAuditUITests.test_historyAndDetailsScreens_passTheAccessibilityAudit`, first error line
  "XCTAssertTrue failed - Details screen not shown" (`AccessibilityAuditUITests.swift`, the failure took 20.6 s)
- Count: 1
- Status: open
- Occurrences:
  - 2026-11-21, local gate on commit 7cd104a8 (13:40:11Z; the next gate run on the same commit passed at 13:52:08Z), re-run: no (a new gate run; the failure is
    `scripts/ui-flake.sh` id `20261121-135208-ios`)
- Notes: the diff of that commit changed no app code (scripts, CI and skills: UI scope `none` for the app, the gate ran the full suites because
  `scripts/pre-push-check.sh` is a heavy script). The other 11 tests of the suite passed in the same run. The screen the test opens after the
  History list is Details; it was not on screen when the test looked. Not shown: whether the History row was not tapped or the navigation was
  slow, and no cause line is in the log.

## ios-ui-a11y-audit-history-tab-tap-lost

- Signature: job `local gate: iOS UI tests`, step `Run iOS UI tests`, test
  `AccessibilityAuditUITests.test_historyAndDetailsScreens_passTheAccessibilityAudit`, first error line
  "XCTAssertTrue failed - Seeded activity row not found" (`AccessibilityAuditUITests.swift`, the failure took 26.0 s)
- Count: 1
- Status: open
- Occurrences:
  - 2026-12-23, local gate on commit ddf188d0, #704 (failed 00:44:36Z; the next gate run on the same commit passed at 01:11:14Z), re-run: no
    (a new gate run; the failure is `scripts/ui-flake.sh` id `20261223-011114-ios`)
- Notes: the test tapped the History tab 14 s after the launch, and the view hierarchy saved at the failure still has the Route tab
  selected: the tap was lost and History was never drawn, so the History changes of #704 are not involved. The other 84 tests of the
  run did not fail. Why the tap was lost is not shown. `ios-ui-details-failed-delete-row-not-found` has the same message in another
  test; whether its tap was lost too is not known.

## ios-ui-a11y-audit-empty-history-tab-tap-lost

- Signature: job `local gate: iOS UI tests`, step `Run iOS UI tests`, test
  `AccessibilityAuditUITests.test_emptyHistory_passesTheAccessibilityAudit`, first error line
  "XCTAssertTrue failed - Empty History not shown" (`AccessibilityAuditUITests.swift`, the failure took 19.2 s)
- Count: 1
- Status: open
- Occurrences:
  - 2026-12-25, local gate on commit 284f17e8, #729 (failed 13:11 local time; the next gate run on the same commit passed), re-run: no
    (a new gate run)
- Notes: the same lost tap as `ios-ui-a11y-audit-history-tab-tap-lost`, in another test: the view hierarchy saved at the failure still has the
  Route tab selected, ten seconds after the tap on History. It was the first test and the first tap of the run, 8 s after the launch. The
  other 30 tests of the run did not fail. Why the tap was lost is not shown.

## ios-ui-repeat-route-tap-lost

- Signature: job `local gate: iOS UI tests`, step `Run iOS UI tests`, test
  `HistoryScreensUITests.test_repeatRoute_nearTheRoute_opensRoute_andStartsTracking`, first error line
  "XCTAssertTrue failed - Route does not show the repeated route" (`XCUIApplication+History.swift:43`)
- Count: 1
- Status: open
- Occurrences:
  - 2026-12-25, local gate on commit b40b76a3, #733 (failed 18:11Z; the next gate run on the same commit, after a restart of the Mac,
    passed at 18:59Z), re-run: no (a new gate run; `scripts/ui-flake.sh` id `20261225-185942-ios`)
- Notes: a lost tap that is not on a tab. The tap on "Repeat route" was synthesized and Detail stayed open. In the test's video Detail is
  drawn and still for about 2 s before the tap, so the test was not too early. A suspect, not proven: before the restart the Mac had been up
  for 41 days, with 5 to 6.6 GB of swap in use and `fseventsd` at a full core, and the gate's iOS package tests took 302 s and 256 s, against
  94 s after it. How to read the next one: `ios-ui-details-failed-delete-row-not-found`, Notes.

## ios-framework-gradle-wrapper-unknown-host

- Signature: job `iOS build — lint, app build, package tests`, step `Build KMP Shared Framework`, first error line
  "Exception in thread "main" java.net.UnknownHostException: services.gradle.org" (the Gradle wrapper's download)
- Count: 1
- Status: open
- Occurrences:
  - 2026-11-25, run 45637384576, #379, re-run: yes (attempt 2 green)
- Notes: infra, no code involved: the same job's cache restores timed out first ("Request timeout:
  /twirp/github.actions.results.api.v1.CacheService/GetCacheEntryDownloadURL", five attempts, and "Failed to restore
  gradle-home-v1"), so the wrapper had no cached distribution and the runner could not resolve the host. The Android job of
  the same run passed.

## ios-ui-live-activity-background-stop-not-ended

- Signature: job `local gate: iOS UI tests`, step `Run iOS UI tests`, test
  `LiveActivityStopUITests.test_stopWithTheAppInTheBackground_discardsTheSession_leavesForTheRouteScreen_andEndsTheLiveActivity`,
  first error line "XCTAssertEqual failed: ("XCTWaiterResult(rawValue: 2)") is not equal to ("XCTWaiterResult(rawValue: 1)") -
  The Live Activity was not ended" (`LiveActivityStopUITests.swift`, `expectNoLiveActivity`, the test took 28.6 s)
- Count: 13
- Status: fixed: no failure of this test in the 78 full iOS UI runs since #479's merge (2026-12-04T07:46Z), 60 gate runs and 18
  full runs of `main`, the last on 15a6082c on 2026-12-08 (`~/agent-workspace/ui-flakes/history.tsv`); the owner's measurement
  below asked for 30 gate runs in a row.
- Fix: #479 (the Live Activity's heartbeat went from 2 s to 60 s, and an update whose shown content did not change is not sent)
- Learned: the tap on the Live Activity's Stop was lost, not the end: in the failing capture the tap never became the intent, and it
  landed 6 to 10 ms after one of the 2 s heartbeat updates. The test's scenario (`RestoredPausedSession`, no location fixes) now
  sends one update at the Resume and then only the 60 s heartbeat, which the 28 s test never reaches (full entry: `LEARNINGS.md`).
- Occurrences:
  - 2026-11-29, local gate on commit 1d0d8dbc (#424; failed 12:51:32Z, the next gate run on the same commit passed at 13:08:26Z),
    re-run: no (a new gate run; `scripts/ui-flake.sh` id `20261129-130826-ios`)
  - 2026-11-29, local gate on commit 872f6fde (#426; failed 14:56:21Z, the next gate run on the same commit passed at 15:18:46Z),
    re-run: no (a new gate run; `scripts/ui-flake.sh` id `20261129-151846-ios`). Between the two gate runs the test alone
    passed 3 times on the same commit (`scripts/ios-ui-tests.sh --tests`).
  - 2026-12-01, local gate on commit e3c93b0c (#464; failed 13:04:04Z, the next gate run on the same commit passed at 13:19:35Z),
    re-run: no (a new gate run; `scripts/ui-flake.sh` id `20261201-131935-ios`). #464 changes how the tracking map draws the
    recorded path; it does not touch the Live Activity or its tests. The test took 28.6 s again.
  - 2026-12-01, local gate on commit 29ce5490 (the epic of the session-ended notification, subtask S1; failed 18:35:40Z, the next
    gate run on the same commit passed at 18:55:13Z), re-run: no (a new gate run; `scripts/ui-flake.sh` id `20261201-185513-ios`).
    S1 changes only `domain`.
  - 2026-12-01, local gate on commit 2bf6e6f4 (the same epic, S2; failed 19:17:55Z), re-run: no. The same gate also failed on
    S2's Android UI tests, so the commit was not run again: S2's next gate, on its fix 5ac02b53, passed the iOS UI tests at
    22:38:57Z. No `scripts/ui-flake.sh` id (no pass followed on the same commit).
  - 2026-12-01, local gate on commit d1652d12 (the same epic, S4 and S5; failed 20:28:48Z), re-run: no. The same gate also failed
    on a race in `SessionEndedNotifierTests`, so the commit was not run again; the iOS UI tests next passed at 00:00:58Z on
    fd4b5778. No `scripts/ui-flake.sh` id.
  - 2026-12-02, local gate on commit fd4b5778 (the same epic, S4 and S5 gated together; failed 00:22:28Z, the next gate run on the
    same commit passed at 00:41:11Z), re-run: no (`scripts/ui-flake.sh` id `20261202-004111-ios`). S4 and S5 add a notifier and its
    UI test; neither touches the Live Activity or `LiveActivityStopUITests`.
  - 2026-12-02, local gate on commit 059c0212 (the same epic, S5 after the integration tip was merged in, the same tree as fd4b5778;
    failed 01:00:53Z, the next gate run on the same commit passed at 01:19:01Z), re-run: no (`scripts/ui-flake.sh` id
    `20261202-011901-ios`).
  - 2026-12-02, local gate on commit c6c2f866 (the same epic, its PR #470; failed 11:02:25Z), re-run: no. The same gate also failed
    its board check; the next gate, on 38c3e238 (a rewording in `CI_FLAKES.md` and in a comment of `config/ui-test-limits.properties`, no iOS code), passed the iOS UI
    tests at 11:22:07Z. No `scripts/ui-flake.sh` id (`config/ui-test-limits.properties` is in both platforms' UI scope by `classify-changes.sh --ui-scope`).
  - 2026-12-02, local gate on commit 27037bcd (the same epic, #470; failed 13:40:21Z, the next gate run on the same commit passed
    at 14:00:04Z), re-run: no (`scripts/ui-flake.sh` id `20261202-140004-ios`). The commit is empty: it only records test evidence in its message.
  - 2026-12-03, local gate on commit f6cf94d9 (#472; failed 10:54:31Z, the next gate run on the same commit passed at 11:14:04Z),
    re-run: no (`scripts/ui-flake.sh` id `20261203-111404-ios`). #472 changes the gate's scripts, skills and the implementer's definition, no app code.
  - 2026-12-03, local gate on commit 37735ee8 (#474; failed 13:10:45Z, the next gate run on the same commit passed at 13:31:25Z),
    re-run: no (`scripts/ui-flake.sh` id `20261203-133125-ios`). #474 changes CI's workflow, tooling scripts, the skills and `CLAUDE.md`, no app code.
  - 2026-12-04, local gate on commit 10d5af5d (#478, the simulator log capture; failed 06:09:19Z, the next gate run on the same
    commit passed at 06:34:50Z), re-run: no (`scripts/ui-flake.sh` id `20261204-063450-ios`). #478 changes the gate's scripts, no
    app code. The first failure with the capture on, kept as `~/agent-workspace/keep-la-flake-20261204-simulator.log`: the tap
    (07:01:34.308 local) never became the intent (no `Handle action`, no `perform()` until the app exited 14 s later), the
    Activity stayed active and was updated every 2 s, and the app's update landed 6 to 10 ms before the tap (07:01:34.298 to .302).
- Escalated to a `BOARD.md` record at count 3; the record was deleted when the entry became fixed.
- Cost in the epic of the session-ended notification (2026-12-01 to 12-02): it failed 7 of the epic's gate runs (24 by the owner's
  count; the run record lists 22 that ended or were stopped). Four of them failed on this flake alone and were run again on the
  same commit, about 1 h 20 min of reruns (19.5, 18.6, 18.0 and 19.7 min by the run record); the other three also failed on
  another step. Every time a commit was run again, the iOS UI tests passed.
- Notes: the wait is the 10 s absence of the Live Activity's Stop button in the Notification Center, after the positive signal
  that the Notification Center was open (that assertion passed). The first commit's diff did not touch the Live Activity or its
  tests; the second (#426) removed the Darwin-notification Stop path, and on it the test passed 4 of 5 runs.
  The other test of the class (Stop with the app terminated) passed in the same run. Not shown: whether the activity ended late
  or the Notification Center kept a stale snapshot of it. Since 2026-12-04 a gate iOS UI run that does not pass keeps the
  simulator's log of the app, ActivityKit, App Intents and SpringBoard next to its step log (`<step>-simulator.log`,
  `scripts/ios-ui-tests.sh`): in a passing run it shows the intent's `perform()` and `Ending activity` about 1 s after the tap.
- Measurement (owner decision of 2026-12-04): the record stays open. The PR that sends Live Activity updates only when what the
  Activity shows changes (heartbeat 60 s, stale window 120 s) is not a fix of this flake: one capture and no source for taps lost
  during a redraw. Every failing gate's capture is read for the distance between the tap and the nearest earlier update (the
  app's `Updating activity` line) and the result added to its occurrence here. The claim is made only after 30 gate runs in a row
  without this failure, counted from that PR's merge (no extra gate runs for it), or after a capture that rules the redraw out.
- Reproduction (2026-12-05, epic `gate-speed-and-live-activity-flake`, subtask S1, option C chosen by the owner): not reproduced.
  - Method: the whole iOS UI suite, 12 iterations of `scripts/heavy-run.sh scripts/ios-ui-tests.sh --sim-log <file>` in the main
    clone on commit db4e42d4 (`main` after #496, which contains #479's 52c778a1), bound 12 iterations or 2 h 45 min. The clone's
    HEAD and an empty `git status --porcelain` were the same before the first iteration and after the last.
  - Result: 12 of 12 passed, each "Executed 28 tests, with 0 failures", 638 to 659 s per iteration (M), 7780 s of wall time
    (19:45:14Z to 21:54:53Z, M). No capture was kept (a passing run deletes it), so there is no tap-to-update distance to add.
    The record's Done when, 5 consecutive local runs of the iOS UI suite, is shown by iterations 1 to 5 (and 1 to 12).
  - Machine state: no Android emulator, no other booted simulator, no other heavy run during the iterations (the heavy-run log
    shows only the 12 iterations), load average 1.8 at the start, swap 1.7 to 3.2 GB used.
  - What it means: at the old rate of about 30 % per suite run, 12 passes in a row has a probability of about 1.4 % (0.70^12),
    so the rate is lower since #479; it is not the proof that the flake is fixed. The 30-gate count (gate runs with an iOS UI
    step since #479's merge, without this failure) stands at 15; the reproduction's runs are not gate runs and do not count.
    The record stays open (option C), and the count keeps growing with the gate runs that run the iOS UI step.
  - The count at the end of the epic's run (its board commit): 21. The 6 gate runs of the run that ran the whole iOS UI suite
    passed `LiveActivityStopUITests`: S3's (29a69038), the two full measurement gates of S4 and S5 (a0bfb29c,
    ba458ac7, scratch commits never merged), S4's (0c1a6ae1), S5's (2a427542) and S6's (02dce7fd). Not counted: the light gates,
    S4's test-only measurement (no UI suite) and S5's selection measurement (a988313e: 7 Route, Accessibility and Launch classes,
    not this test). The whole-branch gate before the epic PR runs after this commit and is not in the 21.

## android-ui-notification-stop-action-hidden

- Signature: job `local measurement: Android UI tests` (`scripts/android-ui-tests.sh --tests`, not the gate), step `Run Android
  UI tests`, test `NotificationStopEndsSessionTest`, first error line "java.lang.AssertionError: the notification's Stop action never
  appeared. Expected value to be not null."
- Count: 1
- Status: fixed (unverified)
- Fix: #481 (the test expands its own notification, found by its body text, when that notification is collapsed)
- Learned: a test that looks for its own notification's action in the shade depends on every other app's notification
  above it; another app's expanded notification collapses it. The test now taps the expand button of its own row only while
  it says "Expand", so it never collapses it again, and taps it again while it is still collapsed.
- Test replaced: `NotificationStopEndsSessionTest` is now `NotificationStopOpensStopSheetTest` (the Tracking redesign epic, A3: Stop
  pauses and opens the stop sheet, it no longer ends the session).
- Occurrences:
  - 2026-12-01, a measurement on the integration branch of the epic of the session-ended notification, with no change to the
    Android foreground notification (the Android code of the integration tip 3837349e), run 4 of 8 (the epic's run record),
    re-run: no (each run is a new emulator). The same test with S2's notification failed 3 of 8 runs in the worker's measurement.
- Notes: on a freshly wiped emulator, a Google Play Protect notification that is posted after the session starts ranks above the
  app's foreground notification and is shown expanded, so TrailMetrics' notification is collapsed and its Stop action is hidden
  (screenshots of the S2 worker's failing run). Not seen in a gate run yet, so `scripts/ui-flake.sh` has no id for it. #481 measured it
  on `scripts/android-ui-tests.sh --tests` runs (each a freshly wiped emulator). Three intermediate versions of the fix failed on
  the collapsed case: one tapped the expand button on every 100 ms poll and could collapse it again (1 of 8 failed), one searched
  too few levels up for the notification's row, 7 on the API 37 image (3 of 8), one tapped it once and Stop still did not appear,
  why not shown (1 of 8). The final version passed 8 runs in a row; which of them had the collapsed notification is not logged.

## android-ui-notification-stop-session-still-idle

- Signature: job `local measurement: Android UI tests` (`scripts/android-ui-tests.sh --tests`, not the gate), step `Run Android
  UI tests`, test `NotificationStopEndsSessionTest`, first error line "java.lang.AssertionError: the session is still Idle after the
  notification's Stop"
- Count: 1
- Status: open
- Test replaced: `NotificationStopEndsSessionTest` is now `NotificationStopOpensStopSheetTest` (the Tracking redesign epic, A3: Stop
  pauses and opens the stop sheet, it no longer ends the session).
- Occurrences:
  - 2026-12-01, the same 8-run measurement as `android-ui-notification-stop-action-hidden`, run 1 of 8, re-run: no.
- Notes: seen once and not explained, and it stays open: #481 fixes the hidden Stop only. Its wording is explained: the message is
  built at the deadline, after the last poll found the session not yet Idle, so "still Idle" means the session reached Idle in
  the last moments of the 15 s wait after the tap, a Stop that took about 15 s, not a comparison that failed. The epic kept no
  log of that run (only the one-line result in its run record), so why the Stop was late is not known. Not seen in the 46 runs
  of #481's measurement.

## android-ui-emulator-already-attached

- Signature: job `local gate: Android UI tests`, step `Run Android UI tests`, before any test, first error line
  "android-ui-tests: emulator-5560 is already attached; it is not started by this run, so it is not reused. Stop it first."
- Count: 1
- Status: open
- Occurrences:
  - 2026-12-01, local gate on commit fd4b5778 (the epic of the session-ended notification, S4 and S5 gated together, gate run 9 of
    the epic by the owner's count; failed 23:44:08Z after 0 s, no test ran; the next gate run on the same commit passed the Android
    UI tests at 00:09:10Z), re-run: no (`scripts/ui-flake.sh` id `20261202-000910-android`).
- Notes: an environment failure, not a test: the emulator of another subtask's worker (S3) was still attached on the dedicated
  serial when the gate's Android UI step started, and `scripts/android-ui-tests.sh` refuses to reuse an emulator it did not start.
  Since #472 the gate checks for it before its long steps (`scripts/check-ui-emulator-free.sh`, the step "ui emulator free") and
  stops in seconds, so this condition now ends the gate as that step's failure, not as a failure of the Android UI tests, and
  `scripts/ui-flake.sh` no longer records it.

## android-ui-process-death-phase2-crashed

- Signature: job `local main run: Android UI tests`, step `Run Android UI tests` (the host-driven block of
  `scripts/android-ui-tests.sh`), test `ProcessDeathPlanPhase2Test`, first error line
  "INSTRUMENTATION_RESULT: shortMsg=Process crashed." (`INSTRUMENTATION_CODE: 0`; phase 1 passed, `OK (1 test)`)
- Count: 2
- Status: fixed (unverified)
- Fix: the PR of the queue entry `android-ui-no-play-store-update` (the script switches the emulator's Play Store off after the boot)
- Learned: an emulator with the Play Store and wiped data updates Play services during the tests; `LEARNINGS.md`, "The Play Store
  updates Play services during a UI run".
- Occurrences:
  - 2026-12-04, local main run on commit 52c778a1 (#479; failed 08:00:17Z, `scripts/main-ui-run.sh`, which added the queue entry
    `main-ui-red-52c778a`), re-run: no (red is red; no pass on that commit yet, so no `scripts/ui-flake.sh` id). The iOS UI
    tests of the same run passed. Log kept: `~/agent-workspace/keep-main-ui-52c778a1-android.log`.
  - 2026-12-10, local gate on commit 1af9d20a (#584; failed 11:11:15Z), re-run: no (the next gate run on the same commit
    passed the Android UI tests at 11:17:36Z; `scripts/ui-flake.sh` id `20261210-111736-android`). Logcat kept:
    `~/agent-workspace/keep-gate-1af9d20a-android-logcat.log`.
- Notes: no Android change explains it. Since the last green full run (45b8cc15, 07:04Z the same day) `main` got #478 (the gate's
  iOS scripts) and #479 (the iOS Live Activity) only: no file under `androidApp/`, `domain`, `data`, `core` or `shared`. The same
  Android tree passed the whole Android UI suite, both phases included, in #478's gates on 10d5af5d and 16eb8342 that morning.
  Not shown: why the process crashed. The app's logcat went with the emulator (`scripts/android-ui-tests.sh` kept no logcat of
  a failing run; the queue entry `android-ui-keep-logcat-on-failure` makes it keep one), and the emulator's own log has no
  crash of its process.
  The kept logcat of 2026-12-10 shows a cause outside the app: Play services updated itself on the emulator during
  phase 2 (`ActivityManager: Force stopping com.google.android.gms ... installPackageLI`); after the test had finished
  (`TestRunner: finished`), the app's Maps module loader killed its own process (`DynamiteLoaderV2Impl: Module config
  changed, forcing restart`, then `Sending signal. PID: 7801 SIG: 9`), which the instrumentation reports as "Process
  crashed.". Whether the occurrence of 2026-12-04 had the same cause is not known (no logcat).
  2026-12-23, by hand and not counted (one test of the normal run, `SessionEndedNotificationOpensFinishCardTest`, so another
  signature): 3 runs in a row ended with "Process crashed". The log of the second shows this same cause, the log of the third the
  same update; with the Play Store off the next 2 runs passed.

## ios-package-route-completion-discard-progress-race

- Signature: job `iOS build — lint, app build, package tests`, step `Run iOS package tests`, package `Tracking`, test
  `TrackingViewModelRouteCompletionTests.test_aDiscardedSession_leavesNoRouteProgressForTheNextScreen`, first error line
  "XCTAssertNotNil failed - A finished session that is not cleared keeps its progress"
- Count: 1
- Status: fixed (unverified)
- Fix: #492 (the test waits for what it asserts: the view model's `trackingState` and `routeProgress` together after the
  start, and the manager's state and `routeProgress` together after the discard)
- Learned: the view model mirrors `trackingState` and `routeProgress` from two separate flows of the manager, and the manager
  sets its state before it clears the progress (`clearSession`), so a wait on one followed by an assertion on the other races;
  see `LEARNINGS.md`, "A wait on one mirrored flow, then an assertion on another".
- Occurrences:
  - 2026-12-05, run 47532414319 (push to `main`, merge of #490, 5dd257d9), re-run: no (a run on `main` is never re-run). The
    test failed after 7.3 s; every other test of the Tracking package and every other package passed. The same tree (4afe8aef,
    the PR head 8c392c65) passed that step in the PR's run 47527753823. The owner acknowledged the run as a new flake.
- Notes: class flake (a race in the test, not the app). 30 local iterations of the test (`-test-iterations 30`) passed on the
  unfixed and on the fixed test alike, so it was not reproduced on demand.

## android-ui-minified-smoke-emulator-reboot

- Signature: job `local gate: Android UI tests`, step the minified app's smoke test (`androidApp:benchmark`
  `connectedBenchmarkAndroidTest`), test `MinifiedAppSmokeTest.theMinifiedAppStartsAndOpensRouteAndHistory` FAILED, first error
  line "com.android.ddmlib.AdbCommandRejectedException: device offline"; the kept device log starts at a fresh boot, no app crash
- Count: 4
- Status: open
- escalated: flake-android-ui-minified-smoke-emulator-reboot
- Occurrences:
  - 2026-12-07, local gate on commit f205e7e0 (#542, android-release-logging; failed 22:45:13Z, the next gate run on the same
    commit passed the Android UI tests at 22:53:52Z), re-run: no (`scripts/ui-flake.sh` id `20261207-225352-android`).
  - 2026-12-16, local gate on commit a87697ee (#651, roadmap-link-check, a tooling change that does not touch the test; failed
    19:40:48Z with "com.android.ddmlib.AdbCommandRejectedException: device offline" after "Starting 1 tests", the next gate run
    on the same commit passed the Android UI tests at 19:49:32Z), re-run: no (`scripts/ui-flake.sh` id `20261216-194932-android`).
    The kept device log is `gate-logs/20261216-203102-37087/16-Android-UI-tests-logcat.log` on the gate machine.
  - 2026-12-21, local gate on commit 90bc6364 (#685, directions-zero-results-constant, a `data` refactor that does not touch
    the test; failed 11:50:32Z: all 35 instrumented tests had passed; in the smoke step the device went offline when the
    test's results were collected, "Failed to retrieve additional test outputs from device" with
    "com.android.ddmlib.AdbCommandRejectedException: device offline" right after "Starting 1 tests", and
    `AndroidTestApkInstallerPlugin.afterAll` failed after that with the same error; the next gate run on the same commit
    passed the Android UI tests at 11:55:48Z), re-run: no (`scripts/ui-flake.sh` id
    `20261221-115548-android`). The kept device log is `gate-logs/20261221-124414-87283/14-Android-UI-tests-logcat.log` on the
    gate machine.
  - 2027-01-02, local gate on commit 52bbf9ff (#785, queue-owner-word-and-ui-reuse, a change of tooling scripts and docs that does
    not touch the test; failed 02:57:18Z in the smoke step with "com.android.ddmlib.AdbCommandRejectedException: device offline"
    after "Starting 1 tests"; the next gate run on the same commit passed the Android UI tests at 03:16:28Z), re-run: no
    (`scripts/ui-flake.sh` id `20270102-031628-android`). The first occurrence with the device log from the emulator's start
    (`gate-logs/20270102-033632-35279/16-Android-UI-tests-logcat-stream.log`, `-emulator.log` and `-boot.log` on the gate
    machine): its last line before the gap is Android force-stopping the app (`am_kill`, 03:57:02.419 local time), no shutdown is
    logged, the next boot begins in the same second, the emulator's process stayed the same ("Boot completed" twice), and the
    boot reason is `reboot`. So the device was reset at once, not shut down; what reset it is not in these logs (the kernel's
    crash records cannot be read on this image).
- Notes: the emulator rebooted during the test. A hand run of the same test on 2026-12-07 (about 19:46Z, before the test was in
  the gate) saw the same reboot ("Instrumentation did not complete", system_server's boot phases in the log). Both times the test
  added and removed the shell's `fused` and `gps` test location providers, the only system-level change it made. The fix
  (`chore/smoke-test-no-mock-location`, a test change: #543 was closed for it) drops the mock location: Route shows its Generate Route button without a start
  point. `fixed` after 5 consecutive passing gate runs of the step with the fix.
  Reopened on 2026-12-16: the fix (#544, merge commit ff2689c9) is in the failed commit a87697ee, so dropping the mock
  location did not stop the device going offline.

## android-ui-notification-stop-session-still-tracking

- Signature: job `local gate: Android UI tests`, step `Run Android UI tests`, test
  `NotificationStopEndsSessionTest.tappingTheNotificationStopEndsTheSession`, first error line "java.lang.AssertionError: the
  session is still Tracking after the notification's Stop"
- Count: 1
- Status: open
- Test replaced: `NotificationStopEndsSessionTest` is now `NotificationStopOpensStopSheetTest` (the Tracking redesign epic, A3: Stop
  pauses and opens the stop sheet, it no longer ends the session).
- Occurrences:
  - 2026-12-07, local gate on commit 3debeff9 (#543, the smoke test without mock locations, which does not touch this test or
    the code it covers; failed 23:25:11Z, the next gate run on the same commit passed the Android UI tests at 23:30:28Z),
    re-run: no (`scripts/ui-flake.sh` id `20261207-233028-android`).
- Notes: not explained. The same test's `android-ui-notification-stop-session-still-idle` is a neighbour (a Stop that took
  about 15 s); here the session had not left Tracking at the 15 s deadline after the tap. The kept device log of the failed run
  is `gate-logs/20261208-001729-69902/82-Android-UI-tests-logcat.log` on the gate machine.

## android-ui-start-marker-measured-to-zero

- Signature: job `local gate: Android UI tests`, step `Run Android UI tests`, test
  `NotificationStopOpensStopSheetTest.fromHistoryTheStopOpensTheSheetAndDiscardGoesBackToHistory`, first error line
  "IllegalStateException: The ComposeView was measured to have a width or height of zero"
- Count: 1
- Status: fixed (unverified)
- Fix: #739 (the markers are drawn without a view of their own)
- Occurrences:
  - 2026-12-26, local gate on commit e4f160e1 (the Tracking redesign epic, A4, which does not touch the marker; failed 14:42:17Z, the
    next gate run on the same commit passed the Android UI tests at 14:47:00Z), re-run: no (`scripts/ui-flake.sh` id
    `20261226-144700-android`).
- Notes: a crash of the app, not of the test: maps-compose 8.3.0 (`rememberComposeBitmapDescriptor`) throws it when it draws
  Route's `StartFinishMarker` while the screen is being left. The app can end the same way for a user who leaves a map in the
  moment its marker is first drawn. Queue entry `marker-crash-when-leaving-a-map`. The kept logs are
  in `keep-failed-A4-gate1/`, in the Tracking redesign epic's folder in the workspace of the gate machine.

## ios-tracking-automatic-start-held-session-wait

- Signature: job `local gate: iOS package tests`, step `iOS package tests`, test
  `TrackingViewModelAutomaticStartTests.test_overASessionThatIsHeld_nothingStarts_alsoNotLater`, first error line "failed -
  Condition not met within 10.0 seconds"
- Count: 1
- Status: fixed (unverified)
- Fix: the PR of the queue entry `ios-sync-with-manager-skipped-value` (a new observation after a value read ahead of it)
- Learned: a `StateFlow` sends nothing when it is back at the value its collector got last, so a value read beside the collector can
  stay for good. The test was right: the app had the defect.
- Occurrences:
  - 2026-12-26, local gate on commit 0ead72f5 (the Tracking redesign epic, I6, which does not touch the test; failed 15:55 local time,
    load average 77), re-run: no. The test had passed in the 5 earlier gates that ran it.
- Notes: `syncWithManager()` could take Paused from the manager while the observer of `currentState` still held Idle, and a change
  back to Idle before the observer resumed was then never sent, so the view model stayed on Paused (21 of 400 rounds of a probe,
  0 of 400 with the fix). The epic's subtask S2 changed the test afterwards. The kept logs are
  in `keep-failed-I6-gate1/`, in the Tracking redesign epic's folder in the workspace of the gate machine.
