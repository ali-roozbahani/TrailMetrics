# iOS (Swift) coverage: research and plan

Status: implemented (queue 7, item 1). The owner approved this plan and the first floors on 2026-12-09 (DesignSystem 94,
History 98, Route 89, Tracking 83). The gate's "iOS package tests" and CI's `ios-build` run with coverage,
`scripts/check-ios-coverage.sh` checks it against `config/ios-package-coverage-floors.properties`, and a re-measure on `main` at
`7b5c152c` gave the same numbers as the table below (no package moved). The plan below is kept as written, except the
floors file's name (`ios-package-coverage-floors`: the planned name repeated the slug of the board record it closed).

## Why

Kotlin coverage is measured and gated: Kover, `config/kover-floors.properties` (floors only go up),
`scripts/check-kover-floors.sh`, `koverVerify` in the gate and CI. The Swift side has no coverage measurement at all,
so a Swift change that drops its tests is seen only in review.

## What was measured

Machine: the gate's Mac (Apple M4), Xcode 27.2 (27B52), 2026-12-09, `main` at `b0e5c47e`. Raw output, kept 3 days:
`~/agent-workspace/cov-research/` (one log and one `.xcresult` per run).

### The tool: `xcodebuild -enableCodeCoverage YES` and `xccov`, not `swift test`

- `swift test --enable-code-coverage` does not work for these packages: it builds for the macOS host, and the packages
  are iOS only. In `DesignSystem`: `'measurementSystem' is only available in macOS 13 or newer`, then
  `error: Build failed`. The packages that link `TrailMetricsShared` (an iOS XCFramework) could not link on the host
  either.
- The gate's own package test command works with two extra arguments. Today (`gate_unit_tests`, "iOS package tests"),
  per package with a `Tests/` directory, after the test-only XCFramework variant is built:

  ```bash
  cd iosApp/Packages/<Name> && xcodebuild test -scheme <Name> \
      -destination "platform=iOS Simulator,id=$SIM_ID" -skipMacroValidation CODE_SIGNING_ALLOWED=NO
  ```

  With coverage, the same command plus `-enableCodeCoverage YES -resultBundlePath <dir>/<Name>.xcresult`, then:

  ```bash
  xcrun xccov view --report --json <dir>/<Name>.xcresult
  ```

  The JSON has one target per package (`"name": "<Name>"`) with `coveredLines`, `executableLines`, `lineCoverage` and a
  `files` list with the same three per file. The test targets and the XCTest helpers are separate targets in the report
  and are not counted.

### The numbers now (line coverage, package tests only)

Two coverage runs per package gave identical numbers (deterministic); a third run did too.

| Package | Whole target | Logic files | View files | Meaningful? |
|---|---|---|---|---|
| DesignSystem | 67/70 = 95.7 % | 67/70 = 95.7 % | none | yes: `MetricsFormat` is 67/67; the 3 missed lines are `Color+TrailMetrics` (colour constants) |
| History | 129/978 = 13.2 % | 129/129 = 100 % | 0/849 = 0 % | logic only: both ViewModels, `SnapshotFile`, `DetailsMapPlan` are fully covered |
| Route | 438/1353 = 32.4 % | 438/481 = 91.1 % | 0/872 = 0 % | logic only: `RouteViewModel` 381/386 |
| Tracking | 1094/2095 = 52.2 % | 1094/1282 = 85.3 % | 0/813 = 0 % | logic only: `TrackingViewModel` 379/407, `TrackingLiveActivityController` 183/183 |
| SharedKit | not measured | | | no: one line, `@_exported import TrailMetricsShared`, and no `Tests/` |
| TestSupport | not measured | | | no: test fakes and wait helpers, no `Tests/`; its quality is judged under review item 5, not by coverage |

"View files" are the files that declare a SwiftUI view or a `UIViewRepresentable` (`some View`, `UIViewRepresentable`):
History's `HistoryView`, `DetailsView`, `DetailsMapView`, `HistoryMetricCell`, `HistoryCard`, `HistoryEmptyView`,
`HistorySurfaces`, `DetailsPanel`; Route's `RouteView`, `StartTrackingPanel`,
`RouteMapView`, `UserProfileSheet`, `LocationDisclosureSheet`, `RouteMapUnavailableView`; Tracking's `TrackingView`,
`TrackingMapView`, `MetricsDisplay`. The package tests never render them (0 % in every one); they are exercised by the
app's UI tests. So a whole-package number mixes two things: it moves when a view grows, whatever the tests do. The logic
number is the one that says whether the package's tests cover its code.

Lowest logic files today, the gaps a floor would hold in place: Tracking's `NotificationCenterClient` (5/35) and
`LiveActivityClient` (10/43), both thin wrappers around system APIs; `RouteUiError+Message` (0/12 in Route and in
Tracking); Route's `GMSMapView+ReduceMotion` (0/15) and `RouteMapConfiguration` (7/18).

### What it adds to the gate's time

Three pairs per package, alternating without and with coverage, same simulator, after the test-only XCFramework was built
(the gate's state at that step):

| Package | Without coverage (s) | With coverage (s) |
|---|---|---|
| DesignSystem | 10, 9, 9 | 9, 8, 8 |
| History | 11, 9, 9 | 10, 9, 9 |
| Route | 13, 10, 11 | 11, 11, 11 |
| Tracking | 20, 19, 19 | 20, 18, 18 |

The difference is inside the run-to-run noise (about ±2 s per package): no measurable cost. Reading one report with
`xccov` takes 0.66 s (Tracking, the largest), so about 3 s for four packages. These runs were warm, like the gate's usual
run; a cold run (a fresh DerivedData) was not measured separately, and the first coverage runs of an earlier batch (10 to
22 s) were in the same range.

## The plan

1. **Measure in the gate's existing step.** The "iOS package tests" step adds `-enableCodeCoverage YES
   -resultBundlePath "$GATE_LOG_DIR/<Name>.xcresult"`; nothing else in the command changes. A new script,
   `scripts/check-ios-coverage.sh`, reads each result bundle with `xccov` and computes the package's logic coverage.
2. **What is counted: the logic files of each package.** The view files are excluded by a list in the floors file (one
   `exclude.<Package>=<file>,<file>` line), not by a pattern in the script: a new view file is then a visible change of
   the file, reviewed like a floor. Rejected alternative: whole-package floors (13 to 52 % today), which fall when a view
   grows and rise when one is deleted, whatever the tests do.
3. **A floors file in the Kover style**, `config/ios-package-coverage-floors.properties`: one `<Package>=<integer>` per package
   with a `Tests/` directory. Floors only go up, and a floor is set as `pr-workflow`, "Coverage ratchet" sets a Kover
   floor: the measured value minus 1 to 2 points, rounded down, so never above what is measured. Proposed first floors
   from the numbers above, for the owner to decide: DesignSystem 94, History 98, Route 89, Tracking 83.
   `scripts/check-ios-coverage.sh` fails when a package's logic coverage is under its floor, when a package with
   `Tests/` has no entry, when an entry has no package, and, against the base like `check-kover-floors.sh`, when a floor
   is lower than on the base. A change of an `exclude.` line is shown by the check as its own line, so review sees a file
   leave the count. Its `--self-test` uses a small fixture report (JSON), so it needs no Xcode.
4. **Where it runs: the gate and CI.** The gate, because it costs nothing measurable and the gate is the check before
   every push (like `koverVerify`). CI's `ios-build` job, because it already runs the same package tests on every full
   or iOS push run of `main` and on an epic PR; the check there costs the same seconds. The self-test of the script goes on
   the tooling list (no Xcode). A test-only gate run that tests only some packages checks only those packages' floors.
5. **The app target's UI tests stay outside.** They run the `Debug-UITest` configuration, which links the test-only
   variant of the framework (ADR-002) and the app's launch seam; they are not the production build, and they are already
   the gate's most expensive step (760 s in the gate of #570), whose classes an epic subtask may narrow (`--ui-select`), so
   their coverage would change with the selection. View coverage through them was not measured here; it could be a
   report-only number later, never a floor.
6. **Rollout:** one PR, protected (the gate, CI and a new script): the step change, the script and its self-test, the
   floors file with the owner's floors, the CODEOWNERS line for the new files, `pr-workflow`'s "Coverage ratchet"
   extended to Swift, `tm-testing` and `tm-ios` naming the floors. Proof as for Kover: set one floor 1 point above the
   measured value and show the gate fail for that package, then restore.

## What it does not cover

- The Kotlin code the iOS app runs (`domain`, `data`, `core`, `shared`): it is measured by Kover on the JVM and its
  floors are in `config/kover-floors.properties`. Swift coverage counts only Swift source of the packages.
- The app target itself (`iosApp/TrailMetrics/`: the composition root, `AppDelegate`, the scene) and the widget
  (`iosApp/TrackingWidget/`): they have no unit-test target; the UI tests reach them.
- The UI-test variant of the framework and `TestSupport`: test code, not production.
- Branch or region coverage: `xccov` reports lines; the floors are line floors, like Kover's.
