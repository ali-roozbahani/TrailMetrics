# iOS cold start: `cold_start_first_frame_ms`

**Simulator numbers.** They describe this code on a simulator on a Mac, not what an iPhone does.

## Result (2026-12-08, the Release build links the release Kotlin framework)

Measured on the branch that gave the Release build the release framework (on top of `main` at 38be2fd4), setup unchanged
except that the Release build now links the **release** Kotlin framework (`scripts/build-kmp-framework.sh`, variant
`release`), with the settled simulator of "How to measure again":

| Metric | Median | Range | Runs |
|---|---|---|---|
| `cold_start_first_frame_ms` (`Duration (AppLaunch)`) | **979 ms** (series 1), 980 ms (series 2) | 970 to 1025 ms; 949 to 1047 ms | 2 series of 20 |
| `FirstScreenAppear` interval | 430 ms, 432 ms | 416 to 445 ms | same |
| `CrashReportingStart`, `KoinStart`, `MapsConfigure` | 2.84, 0.37, 0.03 ms (series 1) | | |

The new baseline of `cold_start_first_frame_ms` is **979 ms**, 1.1% below the 990 ms of 2026-11-29: within the
spread of two series of one setup (0.5% on 2026-11-29), so the release framework makes no measurable difference to the
launch on the simulator. `KoinStart` is about 0.37 ms against 0.64 ms, the one interval that moved.

## Result (2026-11-29, re-measured baseline)

Measured on commit d83fa1e9, setup unchanged (below), with the settled simulator of "How to measure again":

| Metric | Median | Range | Runs |
|---|---|---|---|
| `cold_start_first_frame_ms` (`Duration (AppLaunch)`) | **990 ms** (series 4), 985 ms (series 5) | 963 to 1072 ms; 949 to 1021 ms | 2 series of 20 |
| `FirstScreenAppear` interval | 428 ms, 428 ms | 417 to 471 ms | same |
| `CrashReportingStart`, `KoinStart`, `MapsConfigure` | 2.63, 0.64, 0.04 ms (series 4) | | |

The baseline of `cold_start_first_frame_ms` is **990 ms**, series 4's median: 1.2% below the 1002 ms of 2026-11-26,
so the app's launch did not get slower since then (the eager `trackingSessionManager()` in `TrailMetricsApp.init`
of #416 included). The two medians differ by 0.5%, and neither series has a slow first launch.

Why the series of #422 ran at about twice the baseline (2416 ms before, 2200 ms after): the simulator's own work after
`simctl erase` and boot. Series 1 to 3 of 2026-11-29 show it (one load sample every 10 s, the host's 1-minute load average):

| Series | Before the test | `AppLaunch` median | Range | What the launches show |
|---|---|---|---|---|
| 1 | erase, boot, build (KMP framework included) | 1109 ms | 996 to 2367 ms | launches 1 to 9 at 1.8 to 2.4 s, 10 to 20 at 1.0 to 1.1 s |
| 2 | erase, boot, nothing to build | 1181 ms | 1019 to 2985 ms | launches 1 to 8 at 1.7 to 3.0 s, then 1.0 to 1.4 s |
| 3 | erase, boot, wait until the load is under 3 | 1188 ms | 973 to 1477 ms | launches 1 to 5 at 1.0 s, 6 to 15 at 1.1 to 1.5 s, then 1.0 s |
| 4, 5 | boot without erase, wait until no simulator process is busy, uninstall the app | 990, 985 ms | 949 to 1072 ms | flat |

After the erase the load reached 59 within 30 s of boot (the simulator's `intelligenceplatformd`, SpringBoard,
`healthappd`, `NewsToday2`, `diagnosticd` and others at 50 to 130% CPU each) and took about 4 minutes to fall under 3;
in series 3 a second wave, the simulator's `mediaanalysisd` at about 650% CPU, came 5 minutes after boot, during
launches 6 to 15. In the slow launches every interval is slower by the same factor, also the CPU-only
`CrashReportingStart` and `KoinStart`, so the whole machine was busy, not one phase of the app. On 2026-11-26 the
same effect is in series 3 (launches 1 to 8 at 1.5 to 1.7 s, fewer than half, so its median stayed at 1013 ms) and in
series 2's first two launches; series 1 compiled the app after the boot (its log has about 200 compile steps), which
likely gave the simulator that time.
How long the first-boot work runs, and when its second wave comes, is not under the measurement's control, so
the median of an erase-and-measure series depends on it: #422's two series had more than half their launches in it.
Not found: why the wave was longer or later on 2026-11-29 than on 2026-11-26 (same Xcode 27.2, same runtime 23F77).

## Result (2026-11-26, first baseline)

| Metric | Median | Range | Runs |
|---|---|---|---|
| `cold_start_first_frame_ms` (XCTest `Duration (AppLaunch)`) | **1002 ms** (series 1), 996 ms (series 2) | 954 to 1092 ms; 953 to 1668 ms | 2 series of 20 |
| `CrashReportingStart` interval | 2.75 ms, 2.69 ms | 2.52 to 3.93 ms | same |
| `KoinStart` interval | 0.66 ms, 0.69 ms | 0.60 to 0.92 ms | same |
| `MapsConfigure` interval | 0.06 ms, 0.06 ms | 0.05 to 0.10 ms | same |

The baseline of `cold_start_first_frame_ms` on this setup was **1002 ms**, the median of the first series (re-measured
on 2026-11-29: 990 ms, above).

Noise: the two series' medians differ by 0.6%. Series 2's first two launches (1668 ms and 1178 ms) are its
outliers; without them its range is 953 to 1053 ms. One comparison of two series is not yet a noise model: the
budget's 10% is well above the 0.6% seen here, but more series are needed before a gate (`README.md`).

What the numbers say: the three named phases in `TrailMetricsApp.init` together take under 4 ms of the
roughly 1000 ms. The rest is before `init` (process start, loading the app's frameworks, the Kotlin
framework among them) and after it (the first SwiftUI frame).

## Series 3: the time after `init` (2026-11-26)

`FirstScreenAppear` runs from the end of `TrailMetricsApp.init` to the first `onAppear` of `ContentView`'s
tab view. Same setup and command, one series of 20, measured on the code of commit 2412cc77 (subsystem
`dev.roozbahani.TrailMetrics`):

| Metric | Median | Range |
|---|---|---|
| `cold_start_first_frame_ms` (`Duration (AppLaunch)`) | 1013 ms | 983 to 1661 ms |
| `FirstScreenAppear` interval | 448 ms | 433 to 772 ms |
| `CrashReportingStart`, `KoinStart`, `MapsConfigure` | 2.87 ms, 0.72 ms, 0.07 ms | |

So about 448 ms of the launch is between the end of `init` and the first screen's appearance: building
the first SwiftUI hierarchy (the Route tab, its map view, the History tab) and whatever runs on the main
actor meanwhile. The remaining roughly 550 ms is before `init` and after `onAppear` (the first frame's
render), neither marked. This series' launch median is 1.0% above the baseline (1002 ms): above both earlier medians
(1002 and 996 ms) but inside the range of their runs (953 to 1668 ms). Whether the added signpost costs
anything is not distinguishable from noise in one series.

## Read `FirstScreenAppear` next to `AppLaunch` (2026-12-12)

`AppLaunch` ends at the app's first frame, **also when that frame is empty**. A change that draws an empty frame first therefore
makes `AppLaunch` faster while the user waits longer for the screen. `FirstScreenAppear` shows that, so a comparison reads both.

Run the comparison with one command, never by hand: the script does what this section says, in a fixed order and with a fixed rule.

```bash
scripts/perf/cold-start-compare.sh --before <commit> --after <commit> --platform ios
```

The `theme-tokens` epic (#615) did exactly this: its first frame was empty until the stored theme was read. Its fix draws the first
screen at once when the theme is already known. Medians of 2 series of 20 launches per build, in turns:

| Build | `AppLaunch` | `FirstScreenAppear` |
|---|---|---|
| before the epic (a07222d4) | 1009 ms | 433 ms |
| the epic without the fix (82a1a2aa) | 857 ms | 498 ms |
| with the fix | 1000 ms | 435 ms |

## Setup

- Simulator: `TrailMetrics_UITest` (iPhone 17, iOS 26.5, build 23F77), the pinned simulator of
  `scripts/ios-ui-tests.sh`. On 2026-11-26 and for #422 erased and booted before each series; since 2026-11-29 booted, settled and
  without the app before each series ("How to measure again").
- Host: Mac with Apple M4, 16 GB, macOS 27.2.1; Xcode 27.2 (27B52).
- Build: configuration **Release** of the app and the UI-test target, code coverage off, simulator arm64.
  Not what users run, in three ways:
  - Up to 2026-12-08 the Release build linked the **debug** Kotlin framework: a larger, unoptimised framework.
    Since then a Release build links the release framework ("Result (2026-12-08)").
  - No `GoogleService-Info.plist` was in the app, so crash reporting was not started
    (`CrashReporting.startIfConfigured` returned at once): a build with it pays Firebase's start in
    `CrashReportingStart`.
  - Whether the build had a Maps key was not checked (the agent does not read `Secrets.xcconfig`); the
    launch does not wait for the map either way.
- Metric: `XCTApplicationLaunchMetric()` (launch until the app's first frame), with
  `XCTOSSignpostMetric` for the app's `os_signpost` intervals (`StartupSignposts`, subsystem
  `dev.roozbahani.TrailMetrics`, category `Startup`). Series 1 and 2 were taken at commit 6eafb89, where the subsystem was
  spelled `dev.roozbahani.trailmetrics`; the spelling was then aligned with the app's other logger, nothing else
  changed. Each iteration calls `XCUIApplication().launch()`,
  which terminates the instance of the iteration before.

## How to measure again

Boot the pinned simulator without erasing it (an erase starts the simulator's first-boot work, which slows the
launches for minutes: "Result (2026-11-29)"). Wait until it is settled: no process of the simulator above 20% CPU
and the host's 1-minute load average under 3, both for 60 s in a row (`ps -Ao pcpu,command` lines with `simruntime`
or `CoreSimulator/Devices`, `sysctl -n vm.loadavg`). Then uninstall the app, so the launch starts with an empty data
container as after an erase:

```bash
xcrun simctl uninstall <TrailMetrics_UITest id> dev.roozbahani.TrailMetrics
```

Then run the series from `iosApp/` (through `scripts/heavy-run.sh`, with no other heavy run going):

```bash
TEST_RUNNER_TM_LAUNCH_ITERATIONS=20 xcodebuild test -project TrailMetrics.xcodeproj \
  -scheme TrailMetricsUITests -configuration Release \
  -destination "platform=iOS Simulator,id=<TrailMetrics_UITest id>" -skipMacroValidation \
  -only-testing:TrailMetricsUITests/LaunchPerformanceTests/test_coldLaunch_measuresFirstFrameAndStartupIntervals \
  CODE_SIGNING_ALLOWED=NO ARCHS=arm64 EXCLUDED_ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO \
  -enableCodeCoverage NO 2>&1 | ../scripts/filter-xcode-log.sh
```

`TEST_RUNNER_` variables reach the test only through xcodebuild's environment, not as a build setting
argument. The values are the `measured [Duration (...), s]` lines of the log. The measurement runs only on
request: the gate's iOS UI run and the full run on `main` skip `LaunchPerformanceTests`
(`scripts/ios-ui-tests.sh`, owner decision of 2026-11-26). `scripts/ios-ui-tests.sh --tests
TrailMetricsUITests/LaunchPerformanceTests` also runs it, on the Debug-UITest configuration and the test-only
framework variant, so its numbers are not comparable with these.
