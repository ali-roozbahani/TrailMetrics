# Android cold start: `cold_start_first_frame_ms`

**Emulator numbers.** They describe this code on an emulator on a Mac, not what a phone does.

**The current baseline is the minified build's: 637 ms** (2026-12-09, three series of 20 runs, medians 584 to 786 ms),
in [android-baseline-profile.md](android-baseline-profile.md), which also has the result of the baseline profile (tried,
not shipped: no gain beyond the spread on this emulator). The 852 ms below is of the non-minified build and stays as
the record of that build.

## Result (2026-11-26, baseline)

| Series | Settle after boot | Median `timeToInitialDisplayMs` | Range | Values |
|---|---|---|---|---|
| 1 (not used) | 20 s | 1100 ms | 680 to 2035 ms | 20 of 20 |
| **2 (baseline)** | 180 s | **852 ms** | 597 to 999 ms | 20 of 20 |
| 3 | 180 s | 901 ms | 665 to 1169 ms | 19 of 20 |

The baseline of `cold_start_first_frame_ms` on this setup is **852 ms**, the median of series 2, the first
series taken with the method below.

- Series 1 is not used: 20 s after the boot of a freshly wiped image, the system was still busy with its
  first-boot work, and its runs spread over a factor of three. Waiting 180 s (series 2 and 3) narrowed them.
- Noise: series 3's median is 5.8% above series 2's on the same setup and method. On this emulator that is
  more than half of the budget's 10%, so a single series cannot tell a 10% regression from noise; a gate
  would need several series per side (`README.md`, "No CI gate yet").
- One iteration of series 3 gave no `timeToInitialDisplayMs` (Macrobenchmark recorded its trace but no
  value), so its median is over 19 values.
- `cold_start_fully_drawn_ms` is not measured: the app calls no `reportFullyDrawn`, so there is no
  `timeToFullDisplayMs`.

## A before/after comparison (2026-12-12)

Run the comparison with one command, never by hand: the script does what this section says, in a fixed order and with a fixed rule.

```bash
scripts/perf/cold-start-compare.sh --before <commit> --after <commit> --platform android
```

Comparing two builds needs a **fresh, wiped emulator for each series**, and series of the two builds in turns, for example
before, after, after, before, after, before, before, after. Series after the first on one emulator start are slower, whichever
build runs, so a comparison with several series per start measures the order too.

Four runs compared `main` at a07222d4 with the `theme-tokens` epic at 82a1a2aa (#615), pooled medians:

| Run | Series per emulator start | Before | After | Reading |
|---|---|---|---|---|
| 1 | several | 586 and 777 ms (two series) | 692 and 755 ms (two series) | not usable |
| 2 | several | 659 ms | 754 ms | not usable |
| 3 | several | 633 ms | 729 ms | not usable |
| **4** | **one** | **536 ms** | **569 ms** | +6.3%, slower in 2 of 4 neighbouring pairs |

In run 3 the first series after a start had medians of 504 to 609 ms, and the second and third of 621 to 894 ms, over all three
builds it measured. By the rule set before run 4, "slower" meant a pooled median more than 5% higher and slower in at least 3 of 4
pairs, so run 4 did not show the epic to be slower. It does not rule out a small slowdown.

## Setup

- Emulator: the gate's dedicated AVD `TrailMetrics_UITest` (`scripts/android-ui-tests.sh`): image
  `system-images/android-37.1/google_apis_playstore_ps16k/arm64-v8a`, API 37 (Android 17, build
  CP31.260623.005), 4 cores, 4 GB RAM, emulator 36.6.11.0, started headless with `-wipe-data -no-snapshot` on
  port 5560 for each series. CPU clocks not locked (an emulator cannot lock them).
- Host: Mac with Apple M4, 16 GB, macOS 27.2.1.
- Build: the app's **`benchmark`** build type: the `release` build type as it was then (R8 off, no keep rules,
  `isDebuggable = false`), signed with the debug key so it installs, profileable, and with crash reporting
  collection off. The series were measured before that last setting was added; in a build without
  `google-services.json` it changes only a manifest value that nothing reads, since no Firebase app starts. What it is not:
  - Not minified. Since the release build type turned R8 on (`docs/release/android-release-build.md`), the
    `benchmark` build type that follows it is minified, so a new run measures a different build: its number is not
    comparable with the 852 ms above, and the minified build needs a baseline of its own (the one that represents
    what users will run), measured with this method.
  - No `google-services.json`, so no Firebase app was initialised: the measured start contains no
    Crashlytics. With the file, the `benchmark` build type still has Crashlytics' collection off
    (`crashReportingEnabled = false`, so a benchmark run never reports); its start is then still not the
    release build's. The owner's datum (Crashlytics blocked the main thread 108 ms on the first start, 20 ms
    later, `README.md`) is the cost a build with it adds in `Application.onCreate`.
  - No baseline profile (tried on 2026-12-09 and not shipped: [android-baseline-profile.md](android-baseline-profile.md)), and measured with
    `CompilationMode.None()`: no ahead-of-time compilation, as a fresh install before the system compiles it.
  - Whether the build had a Maps key was not checked (the agent does not read `local.properties`); the
    first frame does not wait for map tiles.
- Benchmark: `androidApp/benchmark`, `ColdStartBenchmark.coldStartToFirstFrame`: Macrobenchmark 1.5.0,
  `StartupTimingMetric`, `StartupMode.COLD` (the process is killed before each iteration), launcher intent
  after `pressHome()`, 20 iterations. Macrobenchmark's emulator check is suppressed
  (`androidx.benchmark.suppressErrors=EMULATOR`) and it labels the output "Running on Emulator".

## How to measure again

Start the AVD as `scripts/android-ui-tests.sh` does (`emulator -avd TrailMetrics_UITest -port 5560 -no-window
-no-audio -no-snapshot -wipe-data -no-boot-anim`), wait for `sys.boot_completed`, then 180 s more, and run
through `scripts/heavy-run.sh` with `ANDROID_SERIAL=emulator-5560`:

```bash
./gradlew :androidApp:benchmark:connectedBenchmarkAndroidTest \
  -Pandroid.testInstrumentationRunnerArguments.androidx.benchmark.suppressErrors=EMULATOR \
  -Pandroid.testInstrumentationRunnerArguments.class=dev.roozbahani.trailmetrics.benchmark.ColdStartBenchmark
```

(The class argument runs this benchmark alone: the module also holds `FirstMapFrameBenchmark` and
`MinifiedAppSmokeTest`.)

The result is in
`androidApp/benchmark/build/outputs/connected_android_test_additional_output/benchmark/connected/<device>/`
(`*-benchmarkData.json`: `metrics.timeToInitialDisplayMs`, with each iteration's value under `runs`, and one
Perfetto trace per iteration). On a real device drop the `suppressErrors` argument.
