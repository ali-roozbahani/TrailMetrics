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

**The method since 2026-12-23** (owner decision, after the two pilots below): both builds run on every emulator start.

- 4 starts of a fresh, wiped emulator, each with 180 s of rest after the boot, then 4 blocks of 10 launches. Starts 1 and 3 run
  before, after, after, before; starts 2 and 4 run after, before, before, after. Every block installs its side's app anew.
- Starts 1+2 and 3+4 are the two pairs. The two orders of a pair cancel what the place of a block does to its time.
- A start's change is the mean of ln(block median) of its two after blocks minus that of its two before blocks; a pair's change is the
  mean of its two starts.
- **`SLOWER` only when both pairs are above +5%.** All four blocks count, and a block needs all its 10 values.
- The Play Store is switched off in starts 3 and 4, as in the pilots, so the method is the one that was tried.
- A start that fails is measured once more from its beginning; the logs of both tries are kept.
- It takes about 27 minutes, builds aside.

**Why.** An emulator start is fast or slow as a whole: of 32 series of 20 launches, 19 had medians around 507 ms and 13 around 590 ms, for
both builds alike. With one build per start, a comparison mostly measured how many slow starts each side got.

**The two pilots (2026-12-23)**, change of the after side per pair, each comparison 4 starts:

| Comparison | Pilot 1, starts 1+2 and 3+4 | Pilot 2, starts 1+2 and 3+4 | Wanted |
|---|---|---|---|
| the same build | +2.05%, +0.21% | -0.63%, +2.32% | not slower |
| the same build again | +2.55%, +1.68% | -2.81%, -2.48% | not slower |
| 60 ms added in `Application.onCreate` | +6.99%, +7.92% | +5.78%, +6.46% | slower |

The rule was chosen after pilot 1 and fixed before pilot 2, so only pilot 2 is a test of it: right in all three. The rule tried first (a
median above 5% and slower in at least 3 of 4 starts) missed the 60 ms in both pilots.

**The first run of the script itself (2026-12-23)**, two commits with the same app code (72256d71 and c03ffbfe): `NOT_SLOWER`, right, with
-8.81% in starts 1+2 and -0.52% in starts 3+4.

**Its limits.** Read a verdict with them:

- **A small delay can be missed.** 60 ms was found with one pair only 0.8 points above the limit, so expect a smaller delay to pass as
  `NOT_SLOWER`. The 60 ms also showed as only 6 to 8%, less than its share of a start of 500 to 600 ms; why is not known.
- **One pair can be far off.** Over the ten pairs that compared the same app code, a pair's change went from -8.81% to +2.55%. A pair as low as
  the first hides a real slowdown of about 10%.
- **How often it gives a false alarm is not known.** The same app code was compared with itself only five times, three of them after the rule was
  fixed. None was called slower.
- **The 4th block is slower, and the cause is not known.** Its median was 1.20 to 1.51 times that of the first three in pilot 1 and 1.07 to
  1.87 times in pilot 2, in all 24 starts, whichever build ran. In some starts the 3rd block is slow already. The pairs cancel it only as far as it is alike in both starts of a pair.
- Times of this method are not comparable with the series and baselines of this page: most of its blocks are not the first on their emulator.

### The method before (2026-12-12 to 2026-12-23)

It is still the one of the first map frame. It used a **fresh, wiped emulator for each series**, and series of the two builds in turns:
before, after, after, before, after, before, before, after. Series after the first on one emulator start are slower, whichever
build runs, so a comparison with several series per start, in no order that cancels it, measures the order too.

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
