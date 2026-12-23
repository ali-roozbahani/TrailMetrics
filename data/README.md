# data

KMP module implementing the repository interfaces declared in `domain`.
Targets: `android`, `iosArm64`, `iosSimulatorArm64` (no `iosX64` — Room 3.0.2
does not publish that target yet).

## What lives here

- **Repository implementations** (`local/repository/`, `directions/`,
  `user/`): `ActivityHistoryRepositoryImpl` (Room), `DirectionsRepositoryImpl`
  (Ktor), `UserProfileRepositoryImpl` (built on the `KeyValueStorage`
  expect/actual), `ThemeModeRepositoryImpl` (`settings/`, the same storage),
  `TrackingSessionStoreImpl` (Room: the in-progress tracking
  session), `RouteDraftStoreImpl` (Room: the route being planned).
- **Room persistence** (`local/`): `TrailMetricsDatabase`, DAOs, entities,
  converters. Fully shared in `commonMain` — Room 3.x provides a
  context-free, Kotlin/Native-compatible builder. On iOS the database file,
  its journal and its directory have the Data Protection class
  `completeUntilFirstUserAuthentication`, set each time Room opens it
  (`DatabaseFileProtection.kt`): tracking saves the session with the device
  locked. The same open excludes the database file and its `-wal`, `-shm` and
  `-journal` files from backup (`DatabaseBackupExclusion.kt`), as Android's
  `allowBackup="false"` keeps the data on the device.
- **Networking** (`directions/`, `common/PlatformHttpClient`): Ktor client,
  with OkHttp (Android) / Darwin (iOS) engines via expect/actual.
- **Koin modules** (`di/`): one `val xModule = module { ... }` per concern
  (`CommonModule`, `DatabaseModule`, `NetworkModule`, `AndroidLocationModule`,
  `IosLocationModule`, etc.). Android- and iOS-specific modules live in
  `androidMain`/`iosMain` respectively; `shared` assembles all of them.
- **Platform abstractions** (`common/`): `expect`/`actual` for
  `KeyValueStorage` (SharedPreferences vs NSUserDefaults), `PlatformHttpClient`
  engine, logger creation, `DatabaseBuilder`, and `SystemClock`'s monotonic
  source (`android.os.SystemClock.elapsedRealtime()` vs
  `clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)`, both counting deep sleep), and
  `SystemTimeZone` (`java.util.TimeZone` vs `NSTimeZone.localTimeZone`).
- **Location & tracking** (`location/`, `tracking/`): Android's
  `AndroidLocationRepositoryImpl` (FusedLocationProviderClient, callback-
  based) vs iOS's `IosLocationRepositoryImpl` (CoreLocation, delegate-based
  via the composition pattern — Kotlin/Native forbids mixing Kotlin and
  Objective-C supertypes directly; `LocationUpdateHub` shares its one location manager
  between the Route screen and a running session). `AndroidTrackingServiceLauncher` starts
  a real foreground Service; `IosTrackingServiceLauncher` toggles CoreLocation
  background updates through the `domain` interface `BackgroundLocationUpdates`, since iOS has no
  foreground-service concept. On Android, `SessionEndedNotifier` (a Koin single with its own
  app-lifetime scope, started by `TrackingService` once it has the manager) posts the "Route
  completed" notification from the manager's `sessionsEndedByItself` event; iOS posts it from the
  `Tracking` package.

## What does NOT belong here

- Business rules that don't need a repository (put those in `domain`'s use
  cases).
- UI-facing error models (`RouteUiError` lives in `core`) — `data` throws/
  returns `domain`'s `RouteError`, never a UI-shaped type.
- Compose or SwiftUI code of any kind.

## Dependencies

`data` depends on `domain` as `implementation`; `shared` gets `domain`
types from its own `api(project(":domain"))` and `export(project(":domain"))`,
not through `data`.

## Extending this module

New repository: define the interface in `domain/repository/`, implement it
here, register it in the matching Koin module in `di/`. If the
implementation needs platform-specific behavior, use `expect`/`actual` —
never `if (Platform.isAndroid)` branching inside shared code.

Kotlin/Native has no reflection: no MockK in `commonTest` (see `domain`'s
README for the same rule) and Room requires the `@ConstructedBy` mechanism
for its expect/actual database constructor. `androidHostTest` is reserved
for tests that genuinely require Robolectric/JVM Android simulation
(`UserProfileRepositoryImplTest`, and the Android subclass of the abstract
`ActivityHistoryRepositoryImplTest`, which supplies an `AndroidSQLiteDriver`
database because `BundledSQLiteDriver` has no host-JVM native library);
everything else that can run via `commonTest` + `kotlin.test` should.
HTTP-level repository tests do: `DirectionsRepositoryImplTest` builds the
real repository on a Ktor `MockEngine` (`ktor-client-mock`, test-only) that
serves a canned Directions JSON response, so it runs on both targets.

The client (`networkModule`) has the Directions call's timeouts (connect 10 s,
socket 15 s, request 30 s) and retries a failed attempt at most twice, with a
short backoff, only after a timeout, a connection failure or an HTTP 5xx
(`NetworkPolicy.kt`, tested in `DirectionsNetworkPolicyTest`).

`DirectionsRepositoryImpl` sends the travel mode it is given (`mode=walking` or
`mode=bicycling`). It returns `RouteError.NoRouteFound` with that mode when the
service has no route (status `ZERO_RESULTS`, or `OK` with no routes),
`RouteError.NoConnection` when the call got
no response after those retries (a timeout or a connection failure), and
`RouteError.DirectionsApiError` for every other directions failure: HTTP,
response parsing or any other non-`OK` status (via `safeApiCall`), and a
malformed overview polyline
(`decodePolyline` throws `IllegalArgumentException` for truncated input and
for a character outside the encoded range `?`..`~`,
which the repository maps). An empty polyline is not an error: it yields a
route with no points.
