# Android baseline profile: tried, not shipped

**Emulator numbers.** They describe this code on an emulator on a Mac, not what a phone does.

Owner decision of 2026-12-09 (queue 7, item 2): try a baseline profile, the dependencies approved, and ship it only if
the median cold start improves by clearly more than the run-to-run spread. **Result: it does not, on this setup, so the
app ships no baseline profile** and has no `profileinstaller` dependency. Its board record is closed with this decision.

## Result

`ColdStartBenchmark` (the method and setup of [android-cold-start.md](android-cold-start.md): AVD `TrailMetrics_UITest`,
API 37, `-wipe-data`, 180 s settle after boot, `StartupMode.COLD`, 20 iterations per series), on the minified
`benchmark` build. Each series ran both methods on the same boot: `coldStartToFirstFrame` (`CompilationMode.None()`, no
profile) and `coldStartToFirstFrameWithBaselineProfile` (`CompilationMode.Partial(BaselineProfileMode.Require)`, the APK's
profile installed and compiled), on an APK that carried the profile. Median `timeToInitialDisplayMs` per series, ms:

| Series | Ran first | Without profile | With profile | With minus without |
|---|---|---|---|---|
| b1 | with | 965 | 1030 | +65 |
| b2 | with | 1026 | 616 | −410 |
| b3 | with | 642 | 601 | −42 |
| b4 | with | 760 | 591 | −169 |
| b5 | with | 695 | 597 | −98 |
| c6 | without | **515** | 558 | +43 |
| c7 | without | **610** | 699 | +89 |
| c8 | without | **489** | 592 | +103 |

- **Order decides, not the profile.** In seven of the eight series the method that ran first after the boot was the
  faster one, whichever it was: with the profile first, four of five series favour the profile; with it second, all three
  favour no profile. Over all eight series the median difference (with minus without) is about 0 ms (the middle two are −42 and
  +43 ms), against a series-to-series range of 489 to 1026 ms for the same build without the profile.
- **Spread.** Within a series the runs spread by about −12 % to +22 % around their median (b3, without: 565 to 782 ms). Between
  series on the same setup and build, the medians without the profile range from 489 to 1026 ms (a factor of 2.1); the
  medians with it from 558 to 1030 ms. The largest gain any series showed (−410 ms, b2) is smaller than that
  range, and the sign of the difference follows the order: this emulator cannot show a gain either way.
- What this does not say: that a profile does nothing. A phone runs the app's code through ART's JIT and the system's
  background compilation, which an emulator on a Mac does not reproduce; the owner's real-device baseline
  (`cold-start-real-device-baseline`) is the place to measure it again.

## The new baseline: the minified build

`cold_start_first_frame_ms` on the minified `benchmark` build (R8 on since 2026-12-07), no profile, `CompilationMode.None()`,
the build `main` ships:

| Series | Median | Range | Values |
|---|---|---|---|
| a1 | 786 ms | 587 to 1075 ms | 20 of 20 |
| a2 | 637 ms | 496 to 759 ms | 20 of 20 |
| a3 | 584 ms | 535 to 739 ms | 20 of 20 |

The baseline of the minified build is **637 ms**, the median of the three series' medians (a1 to a3, taken one after
another on 2026-12-09 on `main` at `7b5c152c`). The 852 ms of 2026-11-26 is of the non-minified build and is not compared
with it. The three medians span 584 to 786 ms (35 %), more than the budget's 10 %: as the cold-start file says, a single
series cannot show a 10 % regression on this emulator.

## How the profile was made (for a later try)

Not in the repository; reproducible from this description. Two build types without R8, because the profile must name the
original classes and methods (R8 rewrites a `src/main/baseline-prof.txt` for the minified build):

- `androidApp/app`: `profileGeneration`, `initWith(benchmark)` with `isMinifyEnabled = false` and
  `isShrinkResources = false` (host tests disabled like `benchmark`); `implementation("androidx.profileinstaller:profileinstaller:1.4.1")`.
- `androidApp/benchmark`: a `profileGeneration` build type like `benchmark`, and in `src/profileGeneration/kotlin/` a
  test with `BaselineProfileRule().collect(packageName = "dev.roozbahani.trailmetrics", includeInStartupProfile = true)
  { pressHome(); startActivityAndWait() }` (from `benchmark-macro-junit4`, already a dependency; no Gradle plugin).
- Command (AVD as above, through `scripts/heavy-run.sh`, `ANDROID_SERIAL=emulator-5560`):

  ```bash
  ./gradlew :androidApp:benchmark:connectedProfileGenerationAndroidTest \
    -Pandroid.testInstrumentationRunnerArguments.androidx.benchmark.suppressErrors=EMULATOR \
    -Pandroid.testInstrumentationRunnerArguments.class=dev.roozbahani.trailmetrics.benchmark.BaselineProfileGenerator
  ```

  The profile is `BaselineProfileGenerator_coldStart-startup-prof.txt` under
  `androidApp/benchmark/build/outputs/connected_android_test_additional_output/profileGeneration/`; copied to
  `androidApp/app/src/main/baseline-prof.txt`. On 2026-12-09 it held 21,024 rules, 1,181 of them for the app's own
  classes.

Why by hand and not the `androidx.baselineprofile` Gradle plugin: `BaselineProfileRule` is already in the approved
benchmark dependency, the plugin would be a second new dependency, and its support for AGP 9.2 was not established;
the hand route needs one build type per module and nothing else.
