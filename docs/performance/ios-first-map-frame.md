# iOS first map frame: `first_map_frame_ms`

**Simulator numbers, network included.** They describe this code on the simulator on a Mac (the Mac's CPU, memory and
internet connection), not what an iPhone on a mobile network does.

## Result (2026-12-10, baseline)

| Series | Median | Range | Values |
|---|---|---|---|
| **1** | **747 ms** | 719 to 787 ms | 20 of 20 |
| 2 | 748 ms | 729 to 793 ms | 20 of 20 |
| 3 | 744 ms | 708 to 777 ms | 20 of 20 |

The baseline of `first_map_frame_ms` on this setup is **747 ms**, the median of the three series' medians (series 1).

- Noise: the series' medians differ by 4 ms (0.5%), and XCTest reports a relative standard deviation of 2.3 to 2.4% per
  series: on this setup a 10% regression (`README.md`) is far above the noise, unlike on the Android emulator
  (`android-first-map-frame.md`, 61% between series).
- Every launch of every series rendered the map: the build carries a working Maps key (not read by the agent; the test
  fails a launch whose map never renders).
- The interval begins in `TrailMetricsApp.init`, after the process has started, so it is shorter than
  `cold_start_first_frame_ms` (979 ms, `ios-cold-start.md`), which counts from the launch; the two are not parts of one
  another.

## What is measured

The app's signpost interval `FirstMapFrame` (subsystem `dev.roozbahani.TrailMetrics`, category `Startup`;
`FirstMapFrameSignpost`, Route package): it begins first thing in `TrailMetricsApp.init` and ends at the first
`mapViewDidFinishTileRendering` of the Route screen's `GMSMapView` in the process (the map has rendered its tiles for
the first time). The launch has the location disclosure accepted (`disclosureAcceptedArguments`), as for a user who
accepted it; the app container is new for each series (uninstalled first), so the system's location prompt can be
shown over Route, which does not stop the map from rendering.

## Setup

- Simulator: the pinned `TrailMetrics_UITest` (iPhone 17, iOS 26.5), booted without erase and settled as
  `ios-cold-start.md` says ("How to measure again": no simulator process above 20% CPU and the host's 1-minute load
  under 3 for 60 s; 60 to 170 s here), the app uninstalled before each series.
- Host: Mac with Apple M4, 16 GB, macOS 27.2.1, Xcode 27.2 (27B52), on its normal internet connection.
- Build: Release (links the release Kotlin framework), commit 4e77251a, with whatever Maps key this Mac's iOS secrets
  config gives (not read).
- Test: `LaunchPerformanceTests.test_coldLaunch_measuresFirstMapFrame`: `XCTOSSignpostMetric` for `FirstMapFrame`, 20
  launches per series (`TEST_RUNNER_TM_LAUNCH_ITERATIONS=20`); each launch waits up to 30 s for the Route map's
  accessibility identifier `route.map.loaded` and fails when it does not come.

## How to measure again

As `ios-cold-start.md` says ("How to measure again": boot without erase, settle, uninstall), with this test alone:

```bash
TEST_RUNNER_TM_LAUNCH_ITERATIONS=20 xcodebuild test -project TrailMetrics.xcodeproj \
  -scheme TrailMetricsUITests -configuration Release \
  -destination "platform=iOS Simulator,id=<TrailMetrics_UITest id>" -skipMacroValidation \
  -only-testing:TrailMetricsUITests/LaunchPerformanceTests/test_coldLaunch_measuresFirstMapFrame \
  CODE_SIGNING_ALLOWED=NO ARCHS=arm64 EXCLUDED_ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO \
  -enableCodeCoverage NO 2>&1 | ../scripts/filter-xcode-log.sh
```

The values are the `measured [Duration (FirstMapFrame), s]` line of the log. The gate's iOS UI run and the full run on
`main` skip the whole `LaunchPerformanceTests` class (`scripts/ios-ui-tests.sh`), this test included.
