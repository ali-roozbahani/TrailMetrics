# Plan: the remaining performance baselines

- **Slug:** performance-baseline-remaining-metrics (board record of the same name)
- **Status:** approved by the owner on 2026-12-09, with the decisions below: the steps are PRs of the local queue, no
  epic integration branch (the steps are independent, and each touches one platform). This file is the plan as approved;
  it is not a status tracker (the PRs and the board record are).
- **Goal:** every metric of `docs/performance/README.md` has a baseline on both platforms, or a recorded owner decision
  not to measure it, and each baseline cell names its setup and links its measurement file (the record's Done when).

## Where it starts (read on `main` at `fbfeb0f1`)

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

**Owner decision 2: not measured before the release, and no seed seam is added now.** Emulator and simulator timing is
too noisy for jank (the cold start already spreads by a factor of 2 between series; frame timing is likely noisier, not
measured). The owner measures it on a real device after the release; the baseline cell of both platforms records the
decision. What follows is the harness that measurement would use, kept for then:

- **Android.** Macrobenchmark `FrameTimingMetric` over a scripted fling (UiAutomator) of the History list, 10 iterations,
  on the minified `benchmark` build. It needs a seeded list in a build the benchmark can reach out of process: a seed
  entry point only in the `benchmark` build type's own source set (`src/benchmark/`, never in `release`), for example an
  exported-false activity or a receiver the benchmark starts with `am`, that inserts N sessions through the real
  repository. The seam is not added (decision 2); a seed size proposed for then: 200 sessions with routes of 600 points,
  about a year of daily use.
- **iOS.** XCTest's scrolling `XCTOSSignpostMetric` (`.scrollDecelerationMetric`, hitches over frames) in a UI test that
  launches a seeded History. The seed today is one activity in the `Debug-UITest` configuration; the plan extends the
  scenario to N activities. The number then describes the Debug-UITest build, not Release: the file says so, and a
  Release number needs a seed path in Release, which the plan does not propose: Release links the production
  framework, which holds no UI-test seam (ADR-002).
- **Cost:** on a device, minutes per series once the seed exists; the seed is the work.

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
  the heavy-run lock for its whole length (the AVD and the simulator share the Mac), so no gate runs meanwhile. Owner
  decision 3: one run per platform, on the emulator and the simulator only, started when the queue waits for the owner
  or at night; a device run is the owner's, later.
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
| 2 | `first_map_frame_ms`, Android and iOS | emulator, simulator | yes, with whatever Maps key the builds on this Mac carry (decision 1) | the first thing a user waits for after the start; same harness as the cold start |
| 3 | `tracking_2h_memory_mb`, `tracking_2h_cpu_pct`, Android and iOS | emulator, simulator | yes, one run per platform, unattended, when the queue waits for the owner or at night (decision 3) | a leak in a long session is the one regression a short test does not show |
| 4 | `alloc_per_location_update_bytes`, ART and Kotlin/Native | emulator, simulator | after | a trace to read by hand per run |
| 5 | `history_scroll_jank_pct`, Android and iOS, and the device runs of the other metrics | the owner's phones | the owner's, after the release (decisions 2 and 3; `cold-start-real-device-baseline` is the first) | the agent has no device; jank is too noisy on the emulator and simulator |

`cold_start_fully_drawn_ms` has no fully-drawn point for now (decision 4): its cell stays "not defined" as a recorded
owner decision.

## The owner's decisions

Owner decisions of 2026-12-09:

1. `first_map_frame_ms`: measured with whatever Maps key the builds on this Mac carry (the agent does not read or check
   it; a run without tiles fails visibly). Yes.
2. `history_scroll_jank_pct` (Android and iOS): not before the release, and no seed seam is added to the code now. Reason:
   emulator and simulator timing is too noisy for jank (the cold start already spreads by a factor of 2 between series;
   frame timing is likely noisier, not measured). The owner measures it on a real device after the release; the baseline
   cell of both platforms records this as an owner decision.
3. The two-hour runs: yes, on the emulator and the simulator only, one run per platform, unattended, started when the
   queue waits for the owner or at night; a device run is the owner's, later.
4. `cold_start_fully_drawn_ms`: no fully-drawn point for now; the cell stays "not defined" as a recorded owner decision.

## Done when

Every metric of `docs/performance/README.md` has a baseline on both platforms or a recorded owner decision not to
measure it now, and each baseline cell names its setup and links its measurement file. The recorded decisions:
`history_scroll_jank_pct` on both platforms (decision 2: the owner's device, after the release) and
`cold_start_fully_drawn_ms` on both platforms (decision 4: not defined), in their `README.md` cells since 2026-12-09.
The baselines to take: `alloc_per_location_update_bytes` (shared, JVM), `first_map_frame_ms`, `tracking_2h_memory_mb` and
`tracking_2h_cpu_pct` on the emulator and the simulator; the ART and Kotlin/Native allocation counts after the release.
