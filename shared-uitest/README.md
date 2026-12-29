# shared-uitest

Test-only KMP module. It builds a **test-only variant** of
`TrailMetricsShared.xcframework` for the iOS UI tests: the same Swift module
as `shared`'s framework, with the same API plus the UI-test seam of this
module. Targets: `iosArm64`, `iosSimulatorArm64` (no Android, no JVM).

`shared` stays the only module that exports production API to iOS;
`shared-uitest` builds only a test-only variant of the same framework, linked
by UI-test builds and the Swift package tests alone (`docs/architecture/ADR-002-shared-umbrella-module.md`,
"Amendment"). No production module depends on this one.

## What lives here

Package `dev.roozbahani.trailmetrics.uitest`, in `src/iosMain`:

- **`UiTestEntry.kt`**: `doInitKoinIosForUiTest(scenario)`, the UI-test
  counterpart of `doInitKoinIos()`. It calls `initKoin()` and then
  `loadKoinModules(...)` with the override module, never
  `initKoin { modules(...) }`, whose modules the production modules would
  replace again.
- **`UiTestScenario.kt`**: the scripted situations (`FailedDelete`,
  `DeleteTwice`, `HistoryWithSnapshot` (which writes its snapshot file into Application Support at launch),
  `HistoryOverTwoMonths` (four activities over two months for the History and Detail spec, their map images written at launch
  as well, under a fixed wall clock in UTC),
  `RepeatRouteNear` and `RepeatRouteTooFar` (the same history with one location fix, on the planned route's first point or
  far from every route; `HistoryOverTwoMonths` itself has none, so a repeated route stays at "Finding your location…"),
  `GenerateTwice`, `GenerateThenReset`, `FinishTwice`, `RouteEndReached` (the walk reaches the route's end once the held call is
  released, so the session ends by itself), `RestoredPausedSession`, `FailedSavesAtStop` (the same session, whose saves fail
  at the stop sheet and whose first `saveActivity` throws), `RestoredPlannedSession` (a paused run along a planned route, for
  the Tracking screenshots), `PlannedSessionOffRoute` (the same run, which leaves the route when it goes on),
  `HeldSessionRead`,
  `NoConnectionThenRoute`, `RouteThroughPins` (each directions request answered with a route through its own points,
  for the Route spec's screenshot classes), `FailedSessionSave`, `LocationIssueThenFailedSessionSave`, `NoLocationAtFirst` (no fix, then a
  location issue, so recording cannot start until Start tries again), and on the production (Room)
  session store `PausedSessionInRoomStore`, `RoomStoredSession`, `ClearedRoomSessionStore` (which clears the
  route-draft table too), and on the production (Room) route-draft store `PlannedRouteInRoomStore` and
  `RoomStoredRoutePlan`, on the production theme repository (user defaults) `ThemeInUserDefaults` and `StoredTheme`,
  `FailedThemeWrite` (storing Dark throws), `StreakNotNear`, `StreakEndsTomorrow` and `StreakEndsToday` (a chain of 5
  active days under a fixed wall clock in UTC, for Route's streak pill), and `NoProfile`, the one with no saved user profile), and each
  one's `scenarioForLaterLaunches`, which a later launch without arguments runs.
- **`UiTestControls.kt`**: the counters a UI test reads (directions
  requests and completions, saves, deletes), whether the unsaved-session
  warning is raised (`isSessionWarningRaised`), whether a scenario on a Room
  store has seeded or cleared it (`isSessionStorePrepared`) and
  `releaseHeldCalls()`.
- **`UiTestPreparedSessionStore.kt`** (`internal`): wraps the production
  session store of those three scenarios; before the first call of a launch it
  replaces what is stored with the paused session, or clears it.
- **`UiTestPreparedRouteDraftStore.kt`** (`internal`): the same for the production route-draft store of
  `PlannedRouteInRoomStore` and `ClearedRoomSessionStore`: before the first call of a launch it clears what is
  stored.
- **`UiTestFakes.kt`**, **`UiTestFixtures.kt`**, **`UiTestMapImage.kt`**, **`UiTestModule.kt`**
  (`internal`): in-memory fakes of `LocationRepository`,
  `TrackingServiceLauncher`, `DirectionsRepository`,
  `ActivityHistoryRepository`, `UserProfileRepository` and `ThemeModeRepository`, their fixed data, the drawn map image of `HistoryOverTwoMonths`,
  and the Koin module that binds them (with a fixed clock, `UiTestFixedClock`, for a scenario that has a `fixedNowEpochMillis`).

Swift sees exactly `doInitKoinIosForUiTest(scenario:)`, `UiTestScenario` and
`UiTestControls` (plain, non-suspend members) of the seam; everything else is
`internal`. No `suspend` function and no `Flow` of the seam is visible to Swift.

The module also holds the Kotlin test support of the Swift package tests
(`iosApp/Packages/*/Tests`), in `testsupport/SwiftTestSupport.kt`:
`SwiftTestFlow<T>` (a cold `Flow` over fixed values), `SwiftFailingTestFlow<T>`,
`SwiftTestScope` (a cancellable `CoroutineScope` with production's context, and its dispatcher for a use case) and
`SwiftTestResult` (boxed `kotlin.Result` values for fakes of
`suspend fun ...: Result<T>` members) and `SwiftTestRepositories` (a real
`UserProfileRepository` on `NSUserDefaults`: the production framework does not
export the `data` module, so Swift cannot construct one). Swift can't build any of these itself: a
Swift-implemented `Flow` violates Kotlin's flow invariant on its first emission,
and `kotlin.Result` isn't exported. They are in the variant and not in
production, so the package tests link the variant; the Swift package tests run
against it in the gate and in CI. `scripts/check-production-framework.sh` fails
when any of them is in the production framework, and
`scripts/check-variant-api.sh` allows them in the variant besides the seam.

The tests in `src/iosTest` (`kotlin.test`) run with
`./gradlew :shared-uitest:iosSimulatorArm64Test`, and in the gate's
`allTests`.

## Build

`./gradlew :shared-uitest:assembleTrailMetricsSharedDebugXCFramework` writes
the variant to `shared-uitest/build/XCFrameworks/debug/`. Don't copy it by
hand: `scripts/build-kmp-framework.sh --variant uitest` builds it, checks
that its API is production's plus this module's declarations, and copies it
over `shared/build/XCFrameworks/debug/TrailMetricsShared.xcframework`, so
`SharedKit/Package.swift` does not change. The next run without
`--variant uitest` puts the production framework back. The gate and CI's
`ios-build` build the variant right before the Swift package tests. Normal Debug and
Release builds never link the variant. The Xcode configuration
`Debug-UITest` and its scheme `TrailMetricsUITests` link it, and the Swift
call site that enters the seam is `TrailMetricsApp.init()`, under
`#if UITEST_SEAM`, when a UI test passes `-uiTestScenario <name>`.

No Kover and no coverage floor: Kover can't measure iOS-only code, so the
build file does not read `config/kover-floors.properties` (like `shared`).
