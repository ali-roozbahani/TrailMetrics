# androidApp/core-testing

Plain Android library module holding test fakes shared by two or more
`androidApp` JVM test source sets. The Android counterpart of
`iosApp/Packages/TestSupport`.

**Consume it only with `testImplementation(project(":androidApp:core-testing"))`.**
Never add it as an `implementation`/`api` dependency of any module: it must stay out of the
production APK graph. `:androidApp:app` consumes it the same way, through `testImplementation`.

## What lives here

- `FakeActivityHistoryRepository`: used by `feature-history`, `feature-tracking` and `feature-route`.
- `FakeLocationRepository`: used by `feature-route` and `feature-tracking`.
- `FakeUserProfileRepository`: used by `feature-route` and `feature-tracking`.
- `FakeThemeModeRepository`: used by `feature-route` and `app`.
- `FakeClock`, `FakeLogger`, `FakeTrackingServiceLauncher`, `FakeTrackingSessionStore`: used by
  `feature-tracking` and `app`.
- `FakeCompassRepository`: used by `feature-tracking` and `app`.
- `FakeMapViewModeRepository`, `FakeRouteDraftStore`, `FakeSnapshotFileDeleter`: used by `app` and, in this order, by
  `feature-tracking`, by `feature-route`, and by `feature-history` and `feature-tracking`.
- `noStreak()` (the real `ObserveStreakUseCase` over an empty history) and `FakeLocalTimeZone`: used by `feature-route`
  and `app`.
- `repeatPositionFrom()` and `repeatRouteInto()` (the real use cases of Repeat route on fakes): used by `feature-route`,
  `feature-history` and `app`.
- `FakeGoogleMap` and `ShadowMapView`: a rendered `GoogleMap` over fake delegates (it records lines, markers, their
  colors, the map style, the camera a map is created with, the camera moves and the bounds a camera is fitted to, and holds `snapshot` callbacks), for a test class with `@Config(shadows = [ShadowMapView::class])`; used by
  `feature-tracking`, `feature-history`, `feature-route` and `app`.

A fake or fixture used by a single feature stays in that feature's
`src/test/.../fakes/` until a second feature needs it.
