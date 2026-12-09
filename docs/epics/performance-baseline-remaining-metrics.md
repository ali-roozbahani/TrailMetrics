# Plan: the remaining performance baselines

- **Slug:** performance-baseline-remaining-metrics (board record of the same name)
- **Status:** plan for the owner's approval (written 2026-12-09). Nothing here is measured or implemented; no harness
  exists yet. After approval, each step below is a PR of the local queue (no epic integration branch: the steps are
  independent, and each touches one platform).
- **Goal:** every metric of `docs/performance/README.md` has a baseline on both platforms, or a recorded owner decision
  not to measure it, and each baseline cell names its setup and links its measurement file (the record's Done when).

## Where it starts (read on `main` at `b2265974`)

- Measured: `cold_start_first_frame_ms` only. Android: Macrobenchmark `ColdStartBenchmark` (`androidApp/benchmark`,
  Macrobenchmark 1.5.0, AVD `TrailMetrics_UITest`, `docs/performance/android-cold-start.md`). iOS: XCTest
  `LaunchPerformanceTests` (`XCTApplicationLaunchMetric` plus `XCTOSSignpostMetric` over the `Startup` signposts of
  `iosApp/TrailMetrics/StartupSignposts.swift`, `docs/performance/ios-cold-start.md`).
- What exists for the rest: Macrobenchmark (it also has `FrameTimingMetric`, `TraceSectionMetric` and
  `MemoryUsageMetric`); XCTest's `measure(metrics:)` with `XCTOSSignpostMetric`; one `OSSignposter` (category
  `Startup`) and no Android trace section; `scripts/simulate-route.sh`, a timed `simctl location set` feed (simulator
  only); Android's fake location and seeded history exist only inside the app's in-process UI tests (`FakeEdges`,
  `FakeEdgesRule`), which a Macrobenchmark (out of process, on the minified build) cannot use; the iOS UI-test variant
  seeds one activity (`UiTestFixtures.seededActivity`).
- Noise on these setups: on the gate's AVD the medians of 20-run cold-start series of one build spread from 489 to
  1026 ms, and the series that ran first after a boot was the faster one (`docs/performance/android-baseline-profile.md`,
  2026-12-09). Every metric below is therefore taken as three series or more, the order of compared builds
  alternated, and its file states the series-to-series spread next to the median.
- Not found: a map-loaded or first-render hook on either platform (`TrailGoogleMap` sets no `onMapLoaded`), any
  allocation harness, kotlinx-benchmark or JMH.

## The metrics, one by one

Each row says the harness, where it runs, the tool (all are in the repository or in the platform SDK, except where
"new tool" says otherwise) and the cost.

### `first_map_frame_ms`

- **Android.** A trace section from `Application.onCreate` to the Route map's `onMapLoaded` callback
  (`android.os.Trace.beginAsyncSection` / `endAsyncSection`, platform API 29+, no new dependency; below API 29 nothing
  is traced), read by Macrobenchmark's `TraceSectionMetric` in a second test of the benchmark module, `StartupMode.COLD`,
  20 iterations. Emulator: yes, the same AVD and method as the cold start.
- **iOS.** An `OSSignposter` interval in the `Startup` category from the existing start to the first
  `mapViewDidFinishTileRendering` of `RouteMapView`'s `GMSMapView`, read by the existing `XCTOSSignpostMetric` pattern of
  `LaunchPerformanceTests`. Simulator: yes.
- **Precondition (owner decision 1):** the map draws tiles only with a valid Maps key. The agent never reads the key;
  the measured build takes whatever `local.properties` and the iOS secrets config of this Mac hold. The harness records
  whether the callback fired (a run whose map never loads fails, so a build without a key gives no number, not a wrong
  one). The tiles come over the network, so the number includes the network: the file says so, and the spread decides
  whether it is usable as a budget.
- **Cost:** one PR per platform (a hook in the map code, a test, a measurement file); a series takes about 10 min on
  either platform, like the cold start.

### `history_scroll_jank_pct`

- **Android.** Macrobenchmark `FrameTimingMetric` over a scripted fling (UiAutomator) of the History list, 10 iterations,
  on the minified `benchmark` build. It needs a seeded list in a build the benchmark can reach out of process: a seed
  entry point only in the `benchmark` build type's own source set (`src/benchmark/`, never in `release`), for example an
  exported-false activity or a receiver the benchmark starts with `am`, that inserts N sessions through the real
  repository. **New seam (owner decision 2):** that entry point, and the seed size N (proposal: 200 sessions with routes
  of 600 points, about a year of daily use).
- **iOS.** XCTest's scrolling `XCTOSSignpostMetric` (`.scrollDecelerationMetric`, hitches over frames) in a UI test that
  launches a seeded History. The seed today is one activity in the `Debug-UITest` configuration; the plan extends the
  scenario to N activities. The number then describes the Debug-UITest build, not Release: the file says so, and a
  Release number needs a seed path in Release, which the plan does not propose: Release links the production
  framework, which holds no UI-test seam (ADR-002).
- **Cost:** emulator and simulator, minutes per series. Medium: the seam is the work.

### `tracking_2h_memory_mb` and `tracking_2h_cpu_pct`

Both come from the same two-hour session, so they share a run per platform.

- **Android.** On the AVD: start a session through the UI (UiAutomator, the benchmark module), feed a 1 Hz fake route
  with the emulator console (`adb emu geo fix <lon> <lat>`, the route file `scripts/routes/sample-loop.csv`, which
  `simulate-route.sh` already reads), and sample every 60 s from the host: `dumpsys meminfo <package>` (total PSS) and
  `/proc/<pid>/stat` (utime + stime). Peak and end PSS, average CPU over wall time. A host script, no new tool.
- **iOS.** On the simulator: the app is a host process, so the host samples it every 60 s (`footprint <pid>`,
  `ps -o time= -p <pid>`) while `scripts/simulate-route.sh` feeds the route. `XCTMemoryMetric` / `XCTCPUMetric`, which the
  README names, measure a block inside a test and are not suited to a two-hour session; host sampling gives the same
  quantities (physical footprint, CPU time). The README's tool cell changes with the first measurement.
- **Duration:** 2 h of session plus about 10 min of boot, build and settle per platform; 4 h 20 min for both.
  **Unattended:** yes, both: a host script starts, feeds, samples, stops and writes the file. **The lock:** each run holds
  the heavy-run lock for its whole length (the AVD and the simulator share the Mac), so no gate runs meanwhile; proposal:
  run them at night or when the queue waits for the owner.
- **What simulator numbers mean:** the simulator runs the app on the Mac's CPU and memory manager: a footprint and a CPU
  share of an M4 core, labeled as such. They show regressions between two builds on that setup; they do not say what a
  phone uses. That needs a device (owner decision 3).

### `alloc_per_location_update_bytes`

- **Shared path first.** The path from one fix to the emitted tracking state is common Kotlin
  (`TrackingSessionManager.observeLocation()`, `domain`). A JVM host test in `domain` drives a counted run of updates
  (1,000 after 100 of warm-up) through a fake location repository and reads the test thread's allocated bytes
  (`com.sun.management.ThreadMXBean.getThreadAllocatedBytes`, in the JDK, no new dependency), divided by the count. It
  runs in seconds, anywhere, without an emulator, and could become a test with a threshold later. It measures the JVM,
  not ART or Kotlin/Native: the file says so.
- **Android (ART).** Not proposed before the release: an allocation count on ART needs a heap profile of the minified
  app (Perfetto's Java heap sampling on the emulator), with a fake feed as for the two-hour run.
- **iOS (Kotlin/Native and Swift).** Instruments Allocations (`xctrace record --template Allocations`, in Xcode) on
  the simulator over a counted run fed by `simulate-route.sh`. Possible on the simulator, but each run needs reading a
  trace by hand: proposed after the release.

## What to measure before the release and what after it

The owner's lean: what runs locally and cheaply first; a metric that needs a real device waits for the owner.

| Order | Metric, platform | Where | Before the release? | Why |
|---|---|---|---|---|
| 1 | `alloc_per_location_update_bytes`, shared (JVM) | host test | yes | seconds, no device, the hot path of every session on both platforms |
| 2 | `first_map_frame_ms`, Android and iOS | emulator, simulator | yes, if the build on this Mac has a working Maps key (decision 1) | the first thing a user waits for after the start; same harness as the cold start |
| 3 | `tracking_2h_memory_mb`, `tracking_2h_cpu_pct`, Android and iOS | emulator, simulator | yes, one run each, unattended | a leak in a long session is the one regression a short test does not show |
| 4 | `history_scroll_jank_pct`, Android | emulator | after, unless the owner approves the seam (decision 2) now | needs a new seed seam in the benchmark build |
| 5 | `history_scroll_jank_pct`, iOS | simulator, Debug-UITest | after | measures a debug configuration only |
| 6 | `alloc_per_location_update_bytes`, ART and Kotlin/Native | emulator, simulator | after | a trace to read by hand per run |
| 7 | every metric on a real device | the owner's phones | the owner's (`cold-start-real-device-baseline` is the first) | the agent has no device |

`cold_start_fully_drawn_ms` stays undefined until the owner names a fully-drawn point (a product choice, decision 4);
this plan does not propose one.

## The owner's decisions

1. `first_map_frame_ms`: measure it with whatever Maps key the builds on this Mac carry (the agent does not read or
   check it; a run without tiles fails visibly)? Recommended: yes.
2. Android History seed: a seed entry point in the `benchmark` build type only, with 200 sessions? Recommended: after
   the release.
3. The two-hour runs: on the emulator and the simulator only before the release, a device run later by the owner?
   Recommended: yes.
4. A fully-drawn point for `cold_start_fully_drawn_ms`: not now.

## Done when

The owner has approved this plan (with the decisions above); then every metric of `docs/performance/README.md` has a
baseline on both platforms or a recorded owner decision not to measure it, each baseline cell names its setup and links
its measurement file.
