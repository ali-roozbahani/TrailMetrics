# androidApp/core-ui

Plain Android library module (**not** KMP). Holds every piece of shared
Compose UI that would otherwise be duplicated across `androidApp/feature-*`.

This module exists separately from the KMP `core` module because the
Compose compiler Gradle plugin instruments every Kotlin compilation in a
module it's applied to, including iOS targets — so Compose code cannot live
inside a KMP module that also targets iOS, even in `androidMain`, without
breaking the iOS build. See `docs/architecture/ADR-003-core-ui-split.md`.

## What lives here

- **`designsystem/theme/`**: the values of `design/tokens.json`. `Color.kt` has one color per token and theme,
  `Theme.kt` (`TrailMetricsTheme`) the light and dark Material3 color schemes, `TrailColors.kt` the seven roles that
  Material does not have (`MaterialTheme.trailColors`: the warning colors, the warning text without a fill, the waypoint
  pin and the live location),
  `Type.kt` the type scale, `TrailSpacing.kt` and `TrailRadius.kt` the spacing and corner radii,
  `TrailElevation.kt` the shadows as Material 3 levels. Screens read the
  roles; the colors themselves are `internal`, except `MapOutlineWhite`, which has no token.
- **`designsystem/component/`**: `MetricCell.kt` and other small, reusable
  Composables shared across two or more feature modules. A Composable used
  by only one feature stays in that feature module — it only moves here
  once a second feature needs it.
- **`designsystem/component/ErrorSnackbarHost.kt`**: the error snackbar of Route, placed at
  the top so it does not cover the bottom controls. Tracking places its snackbars under its own Back row.
- **`designsystem/component/ZoomButtons.kt`**: Zoom in and Zoom out as one group, on Route and Tracking.
- **`designsystem/component/RoundMapButton.kt`**: the round button over a map, on Route, History detail and Tracking.
- **`ui/format/`**: `MetricTexts` (the locale-aware texts of distance, speed, calories and elapsed time:
  ICU `NumberFormat` numbers, unit symbols and placeholders from `res/values/strings.xml`), `rememberMetricTexts()`
  for a composition's locale, and `UnitSystem.kt` (metric or imperial for a locale). `data`'s notifications use it
  through the `NotificationMetricTexts` port, bound in `androidApp/app`.
- **`map/`**: Google Maps Compose components — `TrailGoogleMap`,
  `MapKeeper` (keeps a screen's map while the screen is away; Route's over a visit to History),
  `MapWorldPoint` (where a point is on the map's Mercator world, to place a camera before a map exists),
  `RoutePolyline`, `RoutePolylines` (the lines of a recorded path as `domain`'s `DrawnPath` gives them),
  `CurrentLocationMarker` (the live location as an arrow: flat in 2D, solid in 3D, its size is the caller's;
  `LocationArrow.kt` draws both),
  `StartFinishMarker`. These wrap
  `com.google.maps.android.compose`, which has no iOS equivalent (iOS map
  UI is implemented natively in Swift, in the relevant `iosApp/Packages/*`
  package).
- **`error/RouteUiErrorAndroid.kt`**: the `RouteUiError.stringRes: Int`
  extension mapping `core`'s platform-agnostic error classification to an
  Android `@StringRes` id.
- **`res/values/strings.xml`**: the string resources those mappings point
  to.

## What does NOT belong here

- Anything that has no UI framework dependency — that belongs in the KMP
  `core` module instead, so iOS can share it too.
- Feature-specific screens (`RouteScreen`, `TrackingScreen`, `HistoryScreen`)
  — those stay in their own `androidApp/feature-*` module.

## Dependencies

`core-ui` depends on `core` (for `RouteUiError`) and `domain` (for
`Coordinates` and other models used by map composables).

## Extending this module

Before adding a Composable here, check whether it's actually shared by two
or more feature modules yet. Premature extraction adds an extra module
hop for no benefit — keep new UI local to its feature until a second
consumer shows up.
