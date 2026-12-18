# XCUITest and `shared-uitest`: run, seam, probe, CI

Read from `xcuitest-rules.md`, "XCUITest", and `SKILL.md`, "Fakes over mocks". The rules (determinism D5, flakes D6,
identifiers D7, the project file) are there; this file holds the procedures and the description of
the test seam. The plan and its decisions are in `docs/epics/ios-ui-tests.md`.

## Run

Scheme `TrailMetricsUITests`: in Xcode select it and press ⌘U; from the shell, from `iosApp/`, the
command in `tm-ios` ("Build configurations and schemes", `build-and-schemes.md`): `xcodebuild test -scheme
TrailMetricsUITests` with a concrete simulator id, `-skipMacroValidation`, the arm64 flags,
`CODE_SIGNING_ALLOWED=NO`, piped through `../scripts/filter-xcode-log.sh`. The app needs the
machine's Maps key configuration for the real map; with an empty key the Route tab shows a message
instead of the map (`RouteMapConfiguration.isMapAvailable`), so the Route UI tests that need the
map fail.

`ReleaseSmokeUITests` is the Release-configuration smoke test (owner decision of 2026-12-08): the full suite skips
it, and `scripts/ios-ui-tests.sh --release-smoke` runs it alone with `-configuration Release` (the release Kotlin
framework, no seam), in the full UI run of `main` and its release step (`scripts/main-ui-run.sh`), built from an empty
build folder of its own (`build/release-smoke-derived-data`). It passes a
scenario argument that only a seam build acts on, so on a seam build it is red.

## Variant and seam

The scheme builds `Debug-UITest`, which links the test-only framework variant of `shared-uitest`
and sets `UITEST_SEAM`. Normal Debug and Release builds contain no seam.

A test starts its scenario with `XCUIApplication.launched(scenario:)` (`Support/`), which passes
`-uiTestScenario <name>` (the Kotlin `name` of a `UiTestScenario` entry). `TrailMetricsApp.init()`
then calls `doInitKoinIosForUiTest(scenario:)`; without the argument the app runs the normal
composition root, an unknown name stops it.

`launched(scenario:persistsForLaterLaunches: true)` also passes `-uiTestScenarioPersists YES`: the app then keeps
the scenario's `scenarioForLaterLaunches` in its own UserDefaults (`uiTestPersistedScenario`), and a later launch
without arguments (a relaunch, the process the system starts for the Live Activity's Stop) runs that scenario. A
launch with a scenario and without the flag removes the choice, and so does a launch with no scenario and
`-uiTestNoScenario YES` (`XCUIApplication.launchedWithoutScenario()`, `noScenarioArguments`), which then runs the
normal composition root: `LaunchUITests` and `LaunchPerformanceTests` launch that way, so a choice left by a
tear-down that did not run cannot reach them. `-uiTestProbeHidden YES` makes the probe's text, buttons and
background clear (the buttons stay tappable); only the on-demand class `RouteSpecScreenshotUITests` passes it,
through the `additionalArguments` of `launched` and `launchedRouteScenario`, and that class runs only with
`TEST_RUNNER_ROUTE_SPEC_SCREENSHOTS_DIR` set (epic route-redesign, S2). `PausedSessionInRoomStore`, `RoomStoredSession` and
`ClearedRoomSessionStore` use the production (Room) session store, so a session outlives the process; a test that
uses them clears the store in its tear-down with `XCUIApplication.clearPersistedScenarioAndRoomSessionStore()`.
`PlannedRouteInRoomStore` (cleared at launch) and `RoomStoredRoutePlan` (as stored) use the production (Room)
route-draft store the same way, and `ClearedRoomSessionStore` clears that table too. `ThemeInUserDefaults` (cleared at
launch) and `StoredTheme` (as stored) use the production theme repository (user defaults); `ThemeChoiceUITests` clears it in its
tear-down by launching `ThemeInUserDefaults` without the persist flag.
`FailedThemeWrite` has the in-memory theme, and storing Dark throws: the profile sheet's error line.

Every launch of the UI tests also passes `-locationDisclosureAccepted YES` (`disclosureAcceptedArguments`): the Route
screen's location disclosure then counts as accepted for that launch, through the arguments' domain of the key that
`UserDefaultsLocationDisclosureConsent` reads, without being stored. `launched(scenario:disclosureAccepted: false)` and
`disclosureNotAcceptedArguments` pass `NO` instead, for the disclosure's own tests (`LocationDisclosureUITests`, the
disclosure's case of `AccessibilityAuditUITests`), so the sheet shows whatever an earlier test stored.

## Probe

In a scenario launch the app shows a top-centre overlay: text `uitest.probe` (`refreshes=<n>
directions=<n> directionsDone=<n> saves=<n> deletes=<n> waypoints=<n> warning=<0|1> prepared=<0|1>`: the refresh generation,
the fakes' counters, the Route map's waypoint count, read by reflection from the map's delegate in
`UITestWaypointCount`, -1 if not found, whether the unsaved-session warning is raised, and whether a scenario on
the production session store has seeded or cleared it in this launch), and three buttons:

- `uitest.probe.refresh`: re-reads the counters and increments the generation.
- `uitest.probe.release`: completes every held call, leaves the text alone.
- `uitest.probe.addWaypoint`: adds the next of five fixed Route waypoints and returns at once.
  `UITestWaypointSeam` calls the map delegate's public `didTapAt` with a coordinate from the
  map's projection, so the coordinator and view model run as for a tap and the SDK's gesture
  recognition is the one part skipped; the text stays as it is, a refresh reads the result.

The counters are read only on a refresh tap. `UITestProbe.refreshedCounters()` reads the generation,
taps refresh and returns the text only once its generation is higher, so a read is never older than
its tap (it may time out, never return a stale value; a second tap after 10 s covers a lost one);
`releasedCounters()` taps release, then does the same.

## Shards and CI timing

CI no longer runs the UI tests: the gate and the full run on `main` do, through `scripts/ios-ui-tests.sh`
(the pinned simulator `TrailMetrics_UITest`, iPhone 17, iOS 26.5). The script boots the simulator and
waits for it (`simctl bootstatus -b`) before `xcodebuild`, and prints its pins; the step's log is the
place to time a launch timeout.

No shard step (owner decision of 2026-11-25). The gate and the full run on `main` run
them as one heavy run on one pinned simulator, about 250 s. Parallel simulators do not fit a 16 GB Mac and the
heavy-run lock (`scripts/heavy-run.sh`, one heavy run at a time), and shards run one after another would only add
the launch and boot overhead of each. The trigger to look again is a full run over about 10 minutes; then a
shard step would be a change of `scripts/ios-ui-tests.sh`.

## Fakes in `shared-uitest`

The iOS UI tests' fakes are Kotlin and live in `shared-uitest` (package
`dev.roozbahani.trailmetrics.uitest`, `src/iosMain`), not in `TestSupport`: the app reaches them only
through the test-only variant of the framework, which UI-test builds alone link (ADR-002,
"Amendment"). The production parts are the Room stores and the theme repository of the scenarios that name them
(`UiTestPreparedSessionStore` seeds or clears it before its first use in a launch). Their tests are `kotlin.test` in `shared-uitest/src/iosTest`, run by
`./gradlew :shared-uitest:iosSimulatorArm64Test` and by the gate's `allTests`; the module has no
Kover floor (iOS targets only, which Kover can't measure).
