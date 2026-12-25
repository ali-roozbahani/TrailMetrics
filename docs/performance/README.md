# Performance budget

Owner decisions of 2026-11-26. A performance claim without a number is not accepted: a statement that
something is faster or slower names the measurement (a file under `docs/performance/`) it comes from.

## The budget

- **Baseline.** The first recorded measurement of a metric on a setup is its baseline. A setup is the
  device or emulator or simulator, the OS version and the build type; two numbers are compared only when
  their setups are the same.
- **Budget.** Until the owner sets absolute targets, the budget of every metric is: **no regression of more
  than 10% from the baseline**, compared on the median of the runs.
- **No CI gate yet.** Nothing checks the budget automatically. The first measurements also record how noisy
  each one is (the spread of its runs, and the change between two series on the same setup); a gate is
  designed only once that is known.
- **Emulator and simulator numbers are labeled as such.** They describe the code on that setup, not what a
  user's phone does; a number from a real device says so too.

## When to measure

Owner decision of 2026-12-12. A measurement is made when a change touches what it measures, and before every release. It is not
made for other changes.

**On a change.** `scripts/perf/measure-scope.sh --base "$(git merge-base HEAD origin/main)"` says which measurement a branch calls for; the
gate prints the same answer. For each one that is not `none`:

```bash
scripts/perf/cold-start-compare.sh --before "$(git merge-base HEAD origin/main)" --after HEAD --platform <android|ios>
scripts/perf/cold-start-compare.sh --before ... --after HEAD --platform <android|ios> --metric first-map-frame
```

- Once per PR, before the local review; once per epic, after its last subtask and before the whole-branch review.
- The PR description says the result with its numbers, or `Performance: none called for`.
- Android runs both builds on every emulator start and is `SLOWER` only when both pairs of starts are above +5% (owner decisions of
  2026-12-23, the cold start, and 2026-12-24, the first map frame). For the cold start it can miss a small delay, and a larger one when one pair is far off, and its false-alarm rate is not known: [android-cold-start.md](android-cold-start.md), "Its limits".
  iOS keeps its eight series.
- `SLOWER` stops the PR for the owner, with the numbers. `NO_RESULT` is repeated once and then reported as not measured.
- A listed file that changed only in comments and blank lines calls for nothing (owner decision of 2026-12-23): such lines produce no
  code. The script compares the file's two versions and names it as `not counted`. Every other changed line calls, an import too; a
  file that the script cannot compare for certain calls as well (its header says which).
- A change that the script names but that cannot affect the launch (a moved test hook) may go without a measurement. The PR
  then says so, with the reason.
- **The first map frame on Android is a coarse check** (owner decision of 2026-12-24). It did not see a known delay of 200 ms, and by an
  estimate from few runs it finds only a slowdown of about 25% or more reliably:
  [android-first-map-frame.md](android-first-map-frame.md), "Its limits". Read `SLOWER` there as "look closer", and `NOT_SLOWER` as
  "no large slowdown seen", and say so.

**In a pilot** (owner decision of 2026-12-25). A pilot tries a new way to measure, or a new rule to judge a measurement. Each case of it is
run at least twice and compared with the current method before any advice is given. A pilot that has not done both is reported as
unfinished, with no advice.

**Before a release.** The release documents have the step: cold start and first map frame of the release commit, on both platforms, against
the baselines below and the 10% budget above. A regression over the budget is the owner's decision before the upload. The two-hour tracking
runs are not part of it.

## Metrics

The same names on both platforms. Each measurement file states the metric's name, the tool, the setup, the
build and the number of runs.

| Metric | What it measures | Android | iOS |
|---|---|---|---|
| `cold_start_first_frame_ms` | Process not running; launch from the launcher until the app's first frame is drawn. | Macrobenchmark `StartupTimingMetric`, `timeToInitialDisplayMs`, `StartupMode.COLD` | XCTest `XCTApplicationLaunchMetric` (launch duration to the first frame) |
| `cold_start_fully_drawn_ms` | As above, until a defined fully-drawn point. Neither app defines one today, so it is not measured. | `timeToFullDisplayMs` once the app calls `reportFullyDrawn` | an `os_signpost` interval ending at the same point |
| `first_map_frame_ms` | Launch until the Route screen's map draws its first frame. | a trace section ended by the map's loaded callback | an `os_signpost` interval ended by the map's first render |
| `history_scroll_jank_pct` | Share of frames that missed their deadline during a scripted fling over a seeded History list. | Macrobenchmark `FrameTimingMetric` (frames with `frameOverrunMs` > 0, divided by all frames) | XCTest's scrolling `XCTOSSignpostMetric` (hitch count divided by frame count) |
| `tracking_2h_memory_mb` | Resident memory of the app during a 2-hour tracking session with a fake location feed: peak and at the end. | `dumpsys meminfo` total PSS, sampled | physical footprint (`footprint`), sampled from the host |
| `tracking_2h_cpu_pct` | Average CPU of the app's process over the same session, in percent of one core. | `/proc/<pid>/stat` CPU time over wall time | `ps -o time=` CPU time over wall time, from the host |
| `alloc_per_location_update_bytes` | Bytes allocated on the path from one location update to the emitted tracking state, averaged over a steady run of updates. | allocation tracking over a counted run of updates | Instruments Allocations over a counted run of updates |

## Baselines

| Metric | Android | iOS |
|---|---|---|
| `cold_start_first_frame_ms` | 637 ms (2026-12-09; 852 ms on 2026-11-26 before R8), emulator API 37 (AVD `TrailMetrics_UITest`), `benchmark` build type (release, minified), median of three series of 20 runs ([android-baseline-profile.md](android-baseline-profile.md), method: [android-cold-start.md](android-cold-start.md)) | 979 ms (2026-12-08; 990 ms on 2026-11-29 with the debug Kotlin framework), simulator iPhone 17 / iOS 26.5, Release (links the release Kotlin framework), 20 runs ([ios-cold-start.md](ios-cold-start.md)) |
| `cold_start_fully_drawn_ms` | not defined (no fully-drawn point; owner decision of 2026-12-09: none for now) | not defined (no fully-drawn point; owner decision of 2026-12-09: none for now) |
| `first_map_frame_ms` | 1697 ms (2026-12-10), emulator API 37 (AVD `TrailMetrics_UITest`), `benchmark` build type (release, minified), map tiles over the Mac's network, median of three series of 20 runs (series medians 1275 to 2056 ms) ([android-first-map-frame.md](android-first-map-frame.md)) | 747 ms (2026-12-10), simulator iPhone 17 / iOS 26.5, Release, map tiles over the Mac's network, median of three series of 20 launches (series medians 744 to 748 ms) ([ios-first-map-frame.md](ios-first-map-frame.md)) |
| `history_scroll_jank_pct` | not measured: owner decision of 2026-12-09, too noisy on the emulator; the owner measures it on a real device after the release ([plan](../epics/performance-baseline-remaining-metrics.md)) | not measured: owner decision of 2026-12-09, too noisy on the simulator; the owner measures it on a real device after the release ([plan](../epics/performance-baseline-remaining-metrics.md)) |
| `tracking_2h_memory_mb` | peak 81.8 MB, end 73.4 MB total PSS (2026-12-10), emulator API 37 (AVD `TrailMetrics_UITest`), `benchmark` build type (release, minified), screen on, one fix a second, one run of 120 minutes ([android-tracking-2h.md](android-tracking-2h.md)) | peak 216.9 MB, end 216.8 MB physical footprint (2026-12-10), simulator iPhone 17 / iOS 26.5, Release, app in the foreground, one location a second, one run of 120 minutes ([ios-tracking-2h.md](ios-tracking-2h.md)) |
| `tracking_2h_cpu_pct` | 73.9% of one core (2026-12-10), the same run, the map drawn on the emulator's software GPU ([android-tracking-2h.md](android-tracking-2h.md)) | 13.7% of one core (2026-12-10), the same run ([ios-tracking-2h.md](ios-tracking-2h.md)) |
| `alloc_per_location_update_bytes` | 809 bytes per update for the shared Kotlin path on the JVM (2026-12-10), Mac M4 host, OpenJDK 21, `domain` host test, median of five series of 1,000 updates ([alloc-per-location-update.md](alloc-per-location-update.md)); the ART count is measured after the release ([plan](../epics/performance-baseline-remaining-metrics.md)) | 809 bytes per update for the shared Kotlin path on the JVM (2026-12-10), Mac M4 host, OpenJDK 21, `domain` host test, median of five series of 1,000 updates ([alloc-per-location-update.md](alloc-per-location-update.md)); the Kotlin/Native count is measured after the release ([plan](../epics/performance-baseline-remaining-metrics.md)) |

A cell gets the median, the setup and a link to its measurement file when the first measurement lands. The
metrics still "not measured" are the board epic `performance-baseline-remaining-metrics`.

## Known data from outside this folder

- Firebase Crashlytics' initialisation blocked the main thread in `Application.onCreate` for 108 ms on the
  app's first start and 20 ms on later starts (Android; a datum given by the owner on 2026-11-26, its setup
  not recorded here). Crashlytics runs only in a build that has the owner's `google-services.json`
  (`androidApp/app/build.gradle.kts`), so a measurement states whether its build had it.
