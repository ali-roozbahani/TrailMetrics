# iOS CI job duration: `ios-build` on `main`

**CI runner numbers.** They describe the `ios-build` job of `.github/workflows/ci.yml` on GitHub's hosted
`macos-latest` runner, not the owner's Mac and not the app. This is a CI metric, not one of the app metrics of
[README.md](README.md), "Metrics"; the 10% budget of README.md, "The budget", is not applied to it.

- **Metric:** `ios_ci_job_duration_s`: the `ios-build` job's wall time (job `started_at` to `completed_at`), with
  each step's time and, inside "Run iOS package tests", each package's phases.
- **Tool:** the GitHub Actions API (`actions/workflows/ci.yml/runs?branch=main&event=push`, `runs/<id>/jobs`) and the
  job logs (`gh run view --job <id> --log`).
- **Setup:** image `macos-26-arm64` version 20261123.0526.1, macOS 26.7.2, `Xcode_26.6.app`, region westus, in all 26
  logs. The simulator was an iPhone 17 with iOS 26.5 (23F77). `ci.yml` puts this runner type at 3 CPUs and 7.5 GB.
- **Build:** the job as on `main` at 891332b5 (#457); the jobs did not change between the runs below.
- **Runs:** the last 30 push runs of `main` on `ci.yml`, 46284095676 (2026-11-29 16:27Z, 7d2e4947) to 46551308048
  (2026-12-01 01:11Z, 891332b5). All are full runs: the `plan` job gives `full` for every push. 4 lost their macOS
  runner (below) and are left out of the step times, so **n = 26**.

Each figure is marked **API** (step or job timestamps from the API, to the second) or **log** (the timestamps
GitHub prefixes to the job's log lines; xcodebuild's output reaches them up to about 2 s late).

## The job (API, n = 26)

| | min | median | max |
|---|---|---|---|
| `ios-build` job | 303 s (5:03) | 968 s (16:08) | 1369 s (22:49) |
| runner wait: job `started_at` minus run `created_at` | 8 s | 11 s | 316 s |
| of it, after the `plan` job ended | 2 s | 3 s | 306 s |

The runner wait was about 5 min in 4 runs (46428198814, 46432482244, 46503755876, 46531305313). It was 8 to 20 s in
the other 22. The job's limit is 30 min; the slowest run used 76% of it.

**Lost runner (API, 4 of 30):** 46452931152, 46477500368, 46482025187 and 46483625596. In each, `ios-build` was
`cancelled` 900 to 901 s after `started_at` with no step. Each annotation reads "The job was not acquired by Runner of
type hosted even after multiple attempts". All four are logged in `CI_FLAKES.md`. Two of them were pushes that
`scripts/classify-changes.sh --ci` classifies `light` (441b56e1, d07e5193).

## Steps of `ios-build` (API, n = 26)

The share is the step's total over the 26 runs divided by the job's total.

| Step | min | median | max | share |
|---|---|---|---|---|
| Set up job, Checkout, Select Xcode | 4 s | 6 s | 16 s | 0.7% |
| Install SwiftLint, Run SwiftLint | 2 s | 4 s | 9 s | 0.4% |
| Script self-tests (iOS) | 3 s | 5 s | 13 s | 0.5% |
| Set up JDK 17, Setup Gradle, Read the Kotlin version | 7 s | 16 s | 28 s | 1.7% |
| Cache the Kotlin/Native directory | 11 s | 20 s | 35 s | 2.1% |
| Cache the Swift package downloads | 4 s | 9 s | 17 s | 1.0% |
| Build KMP Shared Framework | 33 s | 89 s | 195 s | 9.8% |
| Production framework check | 2 s | 3 s | 4 s | 0.3% |
| Run iOS simulator tests (Gradle, 4 modules) | 11 s | 48 s | 157 s | 5.7% |
| Generate Secrets.xcconfig | 0 s | 0 s | 1 s | 0.0% |
| Build iOS app | 71 s | 158 s | 250 s | 16.3% |
| No analytics (iOS) | 2 s | 5 s | 10 s | 0.6% |
| Build test-only framework variant | 13 s | 40 s | 75 s | 4.3% |
| **Run iOS package tests** | **125 s** | **558 s** | **813 s** | **53.1%** |
| Post steps (cache save, Gradle, JDK, Checkout), Complete job | 11 s | 28 s | 41 s | 2.9% |

A row that groups several steps gives the min, median and max of those steps' sum per run.

**Three fast runs.** 46398844081, 46520076353 and 46531305313 took 339, 385 and 303 s; the other 23 took 719 to
1369 s. In those three, the heavy steps were 1.7 to 4.5 times faster than their medians: Build KMP Shared Framework took 33 to 40 s,
Build iOS app 71 to 94 s and the package tests 125 to 157 s. Their logs show the same image, Xcode, region and simulator as the rest. Not found: what made
those runners faster. The spread of this job is mostly the runner's speed, not the workflow.

## Inside "Run iOS package tests" (log, n = 26 per package)

The step runs `xcodebuild test` once for each of History, Route and Tracking. DesignSystem, SharedKit and TestSupport
have no `Tests/` and are skipped. The phases are cut at these log lines:

- **resolve:** `Resolve Package Graph` to `Resolved source packages`.
- **prepare:** to `Build description signature`.
- **build:** to the last build command (`Touch …xctest` and similar).
- **launch:** from there to `Test Suite 'All tests' started`.
- **tests:** to the last `Test Suite 'All tests' passed`.
- **bundle:** to `** TEST SUCCEEDED **`.
- **exit:** to the next package's line.

| Package (tests) | total | resolve | prepare | build | launch | tests | bundle | exit |
|---|---|---|---|---|---|---|---|---|
| History (22) | 35 / **195** / 331 | 5 / 9 / 17 | 1 / 6 / 9 | 6 / 16 / 33 | 17 / **101** / 283 | 0 / 2 / 160 | 0 / 2 / 62 | 0 / 4 / 5 |
| Route (64) | 29 / **117** / 293 | 5 / 13 / 23 | 1 / 6 / 17 | 5 / 16 / 27 | 11 / **61** / 129 | 2 / 4 / 139 | 1 / 2 / 55 | 0 / 3 / 6 |
| Tracking (161 to 172) | 58 / **182** / 358 | 4 / 10 / 17 | 1 / 6 / 13 | 6 / 16 / 29 | 10 / **59** / 118 | 5 / 54 / 223 | 1 / 3 / 47 | 0 / 0 / 0 |

Each cell is min / median / max, in seconds. The step's time outside the three packages was 0 to 8 s.

Each phase's share of all package time over the 26 runs:

| Phase | resolve | prepare | build | launch | tests | bundle | exit |
|---|---|---|---|---|---|---|---|
| Share | 6.5% | 3.7% | 10.0% | **49.1%** | **21.8%** | 4.1% | 1.2% |

What the log shows and what it does not:

- **Building is not the cost.** Each package builds in 16 s (median), including the shared targets (SharedKit,
  DesignSystem, TestSupport, the Maps SDK) and the XCFramework processing. Resolution with the SwiftPM download cache
  takes 9 to 13 s. Resolve, prepare and build together are 20% of the step.
- **"Launch" is half the step and the log cannot split it.** Between the last build command and the first test,
  xcodebuild prints nothing. The phase holds the simulator's boot (once, for History), the install of the test
  bundle and the launch of the test runner. History, the first package, takes about 40 s more than the other two
  (median 101 against 59 and 61 s), which fits a boot paid once. In the three fast runs, launch took 38 to 51 s per
  run in total; in the other 23 it took 150 to 410 s. Only one launch phase has a log line: in run 46503755876, History
  waited 283 s. The line is "iOSSimulator: … iPhone 17 … unable to connect to
  "com.apple.instruments.deviceservice.lockdown" - timed out after 120 seconds".
- **"Tests" are short, with long outliers.** The tests themselves take a few seconds (Tracking about 30 to 50 s; its
  `SavedSessionOfferTests` took 14 s in run 46531305313 and 17 s in run 46551308048). Single test cases that normally pass in under 1 s sometimes
  take 30 to 150 s by XCTest's own figure. One example: `MapSnapshotWriterTests.test_discard_removesFile`, the first
  test of the Tracking run that encodes a PNG, took 0.04 to 0.6 s in 11 runs and 6 to 108 s in 15.
  Hypothesis, not shown by these logs: the simulator's own first-boot work slows the machine. That work was measured
  on the owner's Mac ([ios-cold-start.md](ios-cold-start.md), 2026-11-29: load 59 after boot, a second wave about
  5 min later). The CI runner has 3 CPUs for the same work.

## What `ios-build` checks that the gate does not, and the reverse

- **Every push of `main`, whatever its diff** (when these runs were measured; since 2026-12-07 a light push, docs,
  skills or tooling only, skips the job, and since 2026-12-08 an android-only push too, `scripts/classify-changes.sh --github`). The gate's iOS steps run only when the diff has a file under
  `iosApp/`, `domain/`, `data/`, `core/`, `shared/` or `shared-uitest/`, one of the root Gradle files, or
  `scripts/build-kmp-framework.sh`. Markdown does not count. Of the 30 pushes, 9 touched such a file. For the other
  21, CI's job was the only iOS build and test of the commit:
  - 10 of them are `light` (docs, skills, tooling);
  - 11 are `full` for other reasons: Android code, `config/kover-floors.properties`, `.github/workflows/ci.yml` (cdcfe0ce).
- **A clean machine.** CI starts each run with a fresh clone, an empty DerivedData and a simulator just booted. Only
  `~/.konan` and the SwiftPM downloads are restored. The gate reuses the owner's DerivedData and simulator.
- **The current runner image.** CI runs with the runner's Xcode (26.6 in these runs), while the gate uses the Xcode on
  the owner's Mac. A runner image update shows up in the next push run of `main`.
- **The stall limit per package.** CI runs each package under `scripts/run-limited.sh` 600 s; the gate has no limit
  per package.
- **The heavy scripts the job runs** (`scripts/check-production-framework.sh`, `scripts/check-no-analytics-linked.sh`,
  `scripts/swiftlint-pin.sh`, `scripts/run-limited.sh` and the others on `HEAVY_SCRIPTS` in
  `scripts/classify-changes.sh`). A change to one of them makes the gate `full` but not "iOS required". The gate
  then runs their self-tests but not the iOS steps that start them; CI runs both.
- **Not different: the Kotlin/Native simulator tests.** The gate's `allTests` runs `iosSimulatorArm64Test` for
  `domain`, `data`, `shared` and `shared-uitest` (and `core`, which has no tests) on every `full` decision, as
  CI's "Run iOS simulator tests" does (gate log 20261201-015142, `70-unit-tests.log`).
- **The gate only:**
  - the iOS UI tests (`TrailMetricsUITests`, when the UI scope includes iOS); CI runs no UI test, and
    `scripts/main-ui-run.sh` covers `main`;
  - a build with the real `Secrets.xcconfig` (CI writes a placeholder key);
  - the PR's exact head before the merge, where CI tests the commit of `main` after it.

What option 2 of section 7 of the ci-to-main plan ("classify the push") would lose:

- **As written** (skip both build jobs on a `light` push): 10 of these 30 pushes skip the job. Their diffs cannot
  change what the job tests, so no check of the code is lost. Two things are:
  - a runner image change is seen at the next `full` push, not the next push;
  - the `light` allowlist then guards `main` too.

  2 of the 4 lost runners were on such pushes.
- **Narrowed to "iOS or shared files changed"** (skip only `ios-build`): 21 of 30 skip it. This loses the clean-runner
  check of every diff that the gate's iOS list does not name. That list does not name `ci.yml` itself or the heavy
  scripts above; both would have to be added to the push's list.

## Options

The baseline is the median job, 968 s (16:08), and the median package step, 558 s (9:18). Every option changes
`.github/workflows/ci.yml`. All but the first and the last change `scripts/pre-push-check.sh` too, or the gate and
CI would test the packages differently. Both files are protected (`scripts/check-protected-paths.sh`), so the owner
merges the PR. No saving below is measured; each one needs a scratch branch with the change, run by the owner with
`gh workflow run CI --ref <branch>` at least 5 times. The runner's own spread (303 to 1369 s) is larger than any of
these savings, so a smaller series cannot show one.

1. **One `xcodebuild` for all packages** (an Xcode workspace or test plan with the three test targets).
   - **Saving, estimate:** 0.5 to 2 min. One resolve and prepare instead of three saves about 2 × 16 s (median),
     the exit about 7 s, and the shared targets built once instead of three times about 2 × 8 s, so about 1 min. The
     launch phase is unknown: if most of the 59 to 61 s of Route and Tracking is paid once per `xcodebuild`, the
     saving reaches about 2 min. If it is paid per test bundle, it stays near 1 min.
   - **Risk:**
     - isolation per package is lost. With one DerivedData, a package can compile against a product that another
       package built, so a dependency missing from one `Package.swift` would no longer fail;
     - one package's compile error stops the tests of all three;
     - `run-limited.sh` would name a stall for the whole run, not for one package.
   - **Files:** a new workspace or test plan under `iosApp/` (`project.pbxproj` and `Package.swift` are protected),
     `ci.yml`, the gate, and `tm-ios` (`build-and-schemes.md`).
2. **Build once, test without building** (`build-for-testing`, then `test-without-building`).
   - **Saving, estimate:** about 0 on its own. The build is 10% of the step (about 48 s per run) and still runs. A
     second invocation per package adds another resolve and prepare (about +16 s each). Combined into one
     `.xctestrun` for all packages, it is option 1, with option 1's risk.
   - **Use:** it splits build from test in the log exactly.
   - **Files:** `ci.yml` and the gate.
3. **A cache of DerivedData.**
   - **Saving, estimate:** at most the three package builds (48 s median) plus part of "Build iOS app" (158 s
     median), minus the restore and save. The Kotlin/Native cache's 375 MiB took 18 to 30 s to restore and 20 to
     30 s to save, and DerivedData is larger (not measured). A DerivedData cache was measured with the
     Kotlin/Native cache (pair A in `ci.yml`'s comment); its extra saving was inside the run-to-run noise. So: 0 to
     2 min.
   - **Risk:** a stale build product is linked. This is the risk the owner kept open in `ci.yml`.
   - **Files:** `ci.yml` only.
4. **Parallel simulators** (the three packages at once, each on its own simulator).
   - **Saving, estimate:** the upper bound with no contention is the sum minus the longest package, median 290 s
     (4.8 min; 64 to 482 s). On 3 CPUs and 7.5 GB, three simulators, three test runners and three `xcodebuild`
     processes compete for the same CPUs. Launch, the largest phase, is already the slow one on this runner (38 to
     51 s on a fast runner against 150 to 410 s on the others), so the realistic saving is 0 to 3 min.
   - **Risk:** more flakes. The timing tests wait 10 s (`waitUntil`), and a 120 s simulator connection timeout is
     already in the logs.
   - **Files:** `ci.yml` and the gate.
5. **Boot the simulator early** (found here): `xcrun simctl boot "$SIM_ID"` after Checkout, and
   `xcrun simctl bootstatus "$SIM_ID" -b` before the package tests.
   - **Saving, estimate:** about 40 s, History's extra launch time, if the boot then overlaps the Gradle and Xcode
     builds. Those builds use the same 3 CPUs, so they may slow down by as much. The stalls inside the tests happen
     in the third package too, long after the boot, so this option probably does not remove them.
   - **Risk:** low for isolation and for the gate (unchanged).
   - **Files:** `ci.yml` only.
6. **Two macOS jobs in parallel** (app build and lint; package tests) (found here).
   - **Saving, estimate:** wall time down by up to the shorter half, minus the duplicated setup, Kotlin/Native
     restore and framework build (about 2.3 min median).
   - **Risk:** two macOS runners per push. This doubles the exposure to the runner shortage, which lost 4 of 30 jobs.
   - **Files:** `ci.yml`.
7. **Classify the push** (option 2 above).
   - **Saving:** none on a run that goes ahead. It removes the whole job, 16 min of macOS time, on about a third of
     the pushes (10 of 30).
   - **Risk and loss:** as in the section above.
   - **Files:** `scripts/classify-changes.sh` and its fixtures (protected).

## Recommendation

**Leave it as it is.**

- **Nothing waits for the result.** The job runs only on `main` after the merge (#452), and a merge does not wait for
  `main`'s run (`tm-agent-loop`, section 9). Its time only delays when `main`'s result is known: median 16 min,
  slowest 23 min, inside the 30-min limit.
- **The largest share is the runner.** Half the package step (49%) is the simulator launch phase, and the job varies
  from 5 to 23 min on one image. Three runs of the same workflow took 5 to 6.5 min. No option changes the runner.
- **No option has a measured saving above about 2 min,** and each one risks isolation (1, 2), stale products (3),
  flakes (4) or runner exposure (6). Each also changes a protected file. Option 5 is cheap but saves about 40 s,
  inside the runner's spread.
- **The cost that hurts `main` is not the duration.** It is the lost runner (4 of 30 runs). The job's length does not
  change it, and option 2 of the plan reduces it.

If the owner still chooses an option, option 5 is the one with the least risk. Its PR has to show, on at least 5
dispatch runs of the branch against these 26 runs:

- "Run iOS package tests": median below 558 s;
- History's launch phase: about Route's (median 101 s now, against 61 s);
- "Build KMP Shared Framework" (89 s median now) and "Build iOS app" (158 s) not slower by more than the saving;
- the job: median below 968 s.

## How to measure again

1. List the runs:
   `gh api "repos/{owner}/{repo}/actions/workflows/ci.yml/runs?branch=main&event=push&per_page=30"`.
2. For each run, get the jobs: `gh api "repos/{owner}/{repo}/actions/runs/<id>/jobs"`. Take the job named
   `iOS build — …`:
   - a job with an empty `steps` list lost its runner, so leave it out;
   - a step's time is `completed_at` minus `started_at`;
   - the runner wait is the job's `started_at` minus the run's `created_at`.
3. Get the log with `gh run view --job <job id> --log`. The `gh api …/logs` route refuses output that holds terminal
   escape sequences. Remove the first two tab-separated columns and the escape sequences.
4. Cut each package at the lines of the "Inside" section. `--- <Package>: xcodebuild test` starts a package.
