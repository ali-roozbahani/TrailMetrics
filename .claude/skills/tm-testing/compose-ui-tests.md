# Compose UI tests: examples and setup

Read from `compose-ui-test-rules.md`, "Compose UI tests". The rules are there; this file holds the example and the
setup details behind them.

## Robot example

One robot class per screen, every method returns `this` for chaining:

```kotlin
class TrackingScreenRobot(private val rule: AndroidComposeTestRule<*, ComponentActivity>) {
    fun setContent(state: TrackingState, onAction: (TrackingAction) -> Unit = {}) = apply {
        rule.setContent { TrackingScreen(state = state, onAction = onAction) }
    }
    fun assertPauseEnabled() = apply {
        rule.onNodeWithText(string(R.string.btn_tracking_pause)).assertIsEnabled()
    }
    fun clickPause() = apply {
        rule.onNodeWithText(string(R.string.btn_tracking_pause)).performClick()
    }
    private fun string(@StringRes id: Int): String = rule.activity.getString(id)
}
```

The node is found by its visible text (read from the string resource), as the rules in `SKILL.md` say; the
production code has no `testTag`.

## Screen tests through the real ViewModel

`feature-history`'s `DetailsScreenTest`/`HistoryScreenTest` (with `DetailsScreenRobot`/
`HistoryScreenRobot`) are the reference.

- Runner and rule: `@RunWith(RobolectricTestRunner::class)`, `@Config(sdk = [35])` (as in `data`;
  add `qualifiers = "w411dp-h891dp"` when a `LazyColumn` must compose several rows), and
  `createAndroidComposeRule<ComponentActivity>()`.
- Setup: the `<X>Root` is tested, so event handling (navigation callback, snackbar) is covered.
  In `@Before`: `Dispatchers.setMain(UnconfinedTestDispatcher(...))` and
  `startKoin { modules(<feature>UiModule, module { /* fakes from core-testing */ }) }`; in
  `@After`: `stopKoin()` and `resetMain()`. `koinViewModel()` then builds the real ViewModel.
  Navigation lives in `androidApp/app`, so assert on the Root's callback (count its calls).
- Gates: the fake's gate (`deleteActivityGate`, `getActivityGate`, ...) is a `CompletableDeferred`
  the fake awaits. Act, assert nothing happened yet, `complete(Unit)`, `rule.waitForIdle()`, assert.

## Double tap

`performTouchInput { down(center); up(); down(center); up() }`. The injector advances the main
clock by the time between events (whatever `autoAdvance` is), and `click()` includes a move that
takes time, so `click(); click()` lets the first tap's recomposition remove the button and the
second tap hits nothing: the test passes with or without the guard. The check in the working tree
(remove the guard, the test must fail on the doubled call) shows for `DetailsScreenTest`:
`Expected <[1]>, actual <[1, 1]>.`

## Maps

- **No map callback needed.** Wrap the content in `CompositionLocalProvider(LocalInspectionMode
  provides true)`, as the Route, Details and Tracking robots do. maps-compose's `GoogleMap` then
  draws an empty `Box`, so no Maps SDK runs on the JVM; the map's content (polylines, markers) is
  not tested. No production seam is needed for it.
- **Map callback driven** (`MapEffect`, `GoogleMap.snapshot { }`). Render the map, as
  `feature-tracking`'s `TrackingScreenSnapshotTest` does with test sources only
  (`src/test/.../fakes/FakeGoogleMap.kt`):
  - `@Config(shadows = [ShadowMapView::class])` replaces `MapView` with a Robolectric shadow (it
    must extend `ShadowViewGroup`, the shadow of its superclass chain) whose `getMapAsync` answers
    at once with a real `GoogleMap` over `FakeGoogleMap`'s `Proxy` delegate.
  - The test sets `FakeGoogleMap.current` before composing and composes with `LocalInspectionMode`
    false.
  - Every delegate call returns a default except `snapshot` (its callback is delivered with
    `deliverSnapshot(...)`) and `addPolyline` (its points are recorded in `polylinePoints`).
  - A polyline is asserted through `FakeGoogleMap.polylinePoints` (the points of each `addPolyline`
    call), and the colors of lines and markers, the map style and the camera moves through its other records
    (`RouteMapThemeTest`). The camera and bitmap-descriptor factories are fakes
    installed by `FakeGoogleMap.installFactories()`; they are static, so a test that renders no map
    and must see an uninitialized Maps SDK (`TrackingScreenTest`) calls
    `FakeGoogleMap.uninstallFactories()` first. `TrackingScreen` builds its camera update only
    once the map exists.

## State restoration

`StateRestorationTester` (`androidx.compose.ui.test.junit4`) composes the content, then
`emulateSavedInstanceStateRestore()` saves and discards the composition and builds it again from the saved
state: a test sets the state, restores, and asserts it came back. A restoration test is written with the R1
fix (`tm-robustness`) for the state it saves, not before; a red test on `main` fails the gate. Today Tracking
saves state: `RecordingStart` keeps its marks in the `SavedStateHandle` (`TrackingViewModelRestoreTest`
builds the ViewModel again over a copy of them), `TrackingRoot` keeps the answers to its permission questions
in `rememberSaveable`, and `rememberTrackingCamera` the map's camera (where it is, whether it follows, its zoom)
through `TrackingCamera.saver`.

## Device configuration

`DeviceConfigurationOverride` (`androidx.compose.ui.test`) wraps the content under test in a font scale or a
window size, so a screen can be checked at font scale 1.5 and at a compact and an expanded width without a
screenshot tool or an emulator. Assert on nodes (text still shown, the action still reachable), not on pixels.
It has not been run in this repo: try it once under Robolectric (`@Config(sdk = [35])`) before a test relies
on it, and say in the PR if the override has no effect there.
