# Android first map frame: `first_map_frame_ms`

**Emulator numbers, network included.** They describe this code on an emulator on a Mac, with the map tiles loaded
over the Mac's internet connection: not what a phone on a mobile network does. They show a change between two builds
on this setup only when it is larger than the spread below.

## Result (2026-12-10, baseline)

| Series | Median | Range | Values |
|---|---|---|---|
| 1 | 2056 ms | 1358 to 3892 ms | 20 of 20 |
| 2 | 1275 ms | 1059 to 2465 ms | 20 of 20 |
| **3** | **1697 ms** | 1189 to 2898 ms | 20 of 20 |

The baseline of `first_map_frame_ms` on this setup is **1697 ms**, the median of the three series' medians (series 3).

- Noise: the series' medians spread from 1275 to 2056 ms, 61% of the lowest, and the runs of one series by a factor of
  two to three. That is far above the budget's 10% (`README.md`), so on this setup one series, or three, cannot show a
  10% regression; it shows a change of the order of the spread (for example a map that loads seconds later). The
  spread is wider than the cold start's (584 to 786 ms, `android-baseline-profile.md`): the section also holds the
  map's own start and the network fetch of its tiles. Which part varies most is not measured.
- Every iteration of every series loaded the map: the build carries a working Maps key (not read by the agent; the
  harness fails an iteration whose map never loads).

## What is measured

The app's async trace section `first_map_frame` (`FirstMapFrameTrace`, `androidApp/core-ui`): it begins at the start
of `TrailMetricsApplication.onCreate` and ends at the first `onMapLoaded` of the Route screen's map in the process
(maps-compose's callback: the map has drawn its tiles for the first time). The process start before `onCreate`
(fork, class loading) is not in it; `cold_start_first_frame_ms` covers that. The section is traced on API 29 and
above.

The start screen is Route with location granted (the harness grants it before each iteration, as for a user who
granted it), so the map loads at the emulator's location. Without the grant the location disclosure opens over Route
at every start.

## Setup

- Emulator: the gate's AVD `TrailMetrics_UITest`, API 37 (Android 17, build CP31.260623.005), 4 cores, 4 GB RAM,
  emulator 36.6.11.0, started headless with `-wipe-data -no-snapshot` on port 5560 for each series, then 180 s of
  settle after `sys.boot_completed`, as for the cold start (`android-cold-start.md`).
- Host: Mac with Apple M4, 16 GB, macOS 27.2.1, on its normal internet connection.
- Build: the app's `benchmark` build type (release, minified with R8, debug-signed, profileable), commit 8ae331c2,
  with whatever Maps key and `google-services.json` this Mac's `local.properties` gives (not read).
- Benchmark: `androidApp/benchmark`, `FirstMapFrameBenchmark.coldStartToFirstMapFrame`: Macrobenchmark 1.5.0,
  `TraceSectionMetric("first_map_frame", Mode.First)`, `StartupMode.COLD`, `CompilationMode.None()`, 20 iterations;
  each iteration starts the app from the launcher and waits up to 30 s for the Route map's loaded tag
  (`route_map_loaded`, a UI Automator resource id), failing when it does not come.

## Comparing two builds

```bash
scripts/perf/cold-start-compare.sh --before <commit> --after <commit> --platform android --metric first-map-frame
```

**The method since 2026-12-24** (owner decision, as a coarse check): the one of the cold start (`android-cold-start.md`, "The method since
2026-12-23"), with `FirstMapFrameBenchmark`. Both builds run on every emulator start, 4 starts of 4 blocks of 10 launches, and the result
is `SLOWER` only when both pairs of starts are above +5%. It takes about 30 minutes, builds aside.

**The pilot (2026-12-24)**, at 17e59443, one run each:

| Comparison | Starts 1+2 | Starts 3+4 | Result | Wanted |
|---|---|---|---|---|
| the same build | +9.83% | -8.22% | `NOT_SLOWER` | not slower |
| 200 ms added in `Application.onCreate`, inside the measured section | -6.72% | +9.04% | `NOT_SLOWER` | **slower** |

**Its limits.** The first is measured. The next three are estimates from few runs (the eight emulator starts of the pilot, and the
series of the P4 comparison below, taken hours earlier), not proven numbers:

- **It did not see a known delay of 200 ms**, about 9% of the median of 2268 ms. The median of all launches rose by only 70 ms, and the
  mean change per start went from -193 to +258 ms. With the same build on both sides it went from -488 to +818 ms, so the noise is
  larger than the delay.
- Estimate: it reliably finds only a slowdown of about 25% (500 to 600 ms) or more.
- Estimate: it calls the same build slower in about 1 of 10 runs.
- Estimate: it has about half the noise of the method before, with 4 emulator starts instead of 8. To find 9% reliably it would need
  about 50 starts, 6 hours.
- The cause of the noise is not measured. A guess: the map tiles, which come over the network.

So `NOT_SLOWER` says "no large slowdown seen", and `SLOWER` says "look closer".

### The method before (2026-12-13 to 2026-12-24)

Eight series of 20 launches, each on a fresh emulator with one build (`android-cold-start.md`, "The method before"). **It was never
tested with a known delay**, so the slowdown it could find is not known. For P4 (#719) it contradicted itself: it called the branch
slower than `main` (+42.0%), and with the roles swapped `main` slower than the branch (+18.9%), so at least one of the two was wrong.

## How to measure again

This measures one build, for a baseline or a release. To compare two builds, see "Comparing two builds".

As for the cold start (`android-cold-start.md`, "How to measure again"): start the AVD, wait for the boot and 180 s
more, then, through `scripts/heavy-run.sh` with `ANDROID_SERIAL=emulator-5560`, run this class alone:

```bash
./gradlew :androidApp:benchmark:connectedBenchmarkAndroidTest \
  -Pandroid.testInstrumentationRunnerArguments.androidx.benchmark.suppressErrors=EMULATOR \
  -Pandroid.testInstrumentationRunnerArguments.class=dev.roozbahani.trailmetrics.benchmark.FirstMapFrameBenchmark
```

The result is `metrics.first_map_frameFirstMs` in the `*-benchmarkData.json` under
`androidApp/benchmark/build/outputs/connected_android_test_additional_output/benchmark/connected/<device>/`. Take
three series, each on a fresh boot of the AVD; the next boot waits until the previous emulator has left `adb devices`.
