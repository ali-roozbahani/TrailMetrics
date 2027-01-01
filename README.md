# TrailMetrics

![CI](https://github.com/ali-roozbahani/TrailMetrics/actions/workflows/ci.yml/badge.svg)

TrailMetrics is a GPS activity tracker for Android and iOS. You plan a route on a map, record a run, a ride or a walk live, and keep every activity with its map, distance, time, speed and calories.

It is a portfolio project that started as an Android app. Today the business logic is shared in Kotlin Multiplatform, each platform has its own native UI (Jetpack Compose and SwiftUI), and an AI coding agent writes the code inside a fixed, checked [workflow](#how-it-is-built).

- **Plan:** tap waypoints and get a walking or cycling route.
- **Track:** a live 2D or 3D map, pause and resume, and a Stop that pauses and asks before anything is saved or discarded. Tracking goes on in the background, with a notification on Android and a Live Activity on iOS.
- **Look back:** a history with map pictures, the planned route next to the recorded one, a streak of active days, and a button that repeats a route.

<table width="100%">
  <tr>
    <th width="16%"></th>
    <th width="28%">Route planning</th>
    <th width="28%">Tracking</th>
    <th width="28%">History</th>
  </tr>
  <tr>
    <td align="center"><b>Android</b></td>
    <td><img width="100%" alt="Android — Route planning" src="docs/screenshots/android-route.png" /></td>
    <td><img width="100%" alt="Android — Tracking" src="docs/screenshots/android-tracking.png" /></td>
    <td><img width="100%" alt="Android — History" src="docs/screenshots/android-history.png" /></td>
  </tr>
  <tr>
    <td align="center"><b>iOS</b></td>
    <td><img width="100%" alt="iOS — Route planning" src="docs/screenshots/ios-route.png" /></td>
    <td><img width="100%" alt="iOS — Tracking" src="docs/screenshots/ios-tracking.png" /></td>
    <td><img width="100%" alt="iOS — History" src="docs/screenshots/ios-history.png" /></td>
  </tr>
</table>

## How it is built

<a href="docs/workflow/workflow-map.md"><img width="100%" alt="The workflow in four columns: the human decides, chat Claude designs, the agent builds, the checks stop bad work. Every step is described in docs/workflow/workflow-map.md." src="docs/workflow/workflow-map.svg" /></a>

- **The human** decides what is built and why, approves designs, and merges every change to a protected file.
- **Chat Claude** turns an idea into a design, and reads the diff before the human merges.
- **The agent** (Claude Code) writes the code, tests and docs, opens the pull request, and merges it alone only when six conditions hold.
- **The checks** run before every push: quick checks, a review by a separate AI, then the full gate. Red work goes back; when it is still red after two fixes, the agent stops and asks.

A big change runs as an *epic*: the human approves a written plan, worker agents build the parts, and one pull request brings them in.

Every step, with the file that holds its rule: [the workflow map in detail](docs/workflow/workflow-map.md).

## Architecture

Clean Architecture, with the dependencies pointing inward: `domain` is pure Kotlin and knows neither platform. Logic, storage, networking and the list of screens are shared. The UI is native, and [Compose Multiplatform is left out on purpose](docs/architecture/ADR-001-no-compose-multiplatform.md).

| Module | What it holds |
|---|---|
| `domain` | Models, use cases, repository interfaces, the tracking session |
| `data` | Repositories, database, network, location services per platform |
| `core` | The screens of the app (`AppRoute`) and the error types both UIs show |
| `shared` | Dependency injection, and the framework that iOS links |
| `androidApp/*` | The Compose app: one module per feature, plus `core-ui` |
| `iosApp/*` | The SwiftUI app: one Swift package per feature, `DesignSystem`, the Live Activity widget |

The full picture: [architecture overview](docs/architecture/OVERVIEW.md) and [notable engineering decisions](docs/architecture/engineering-decisions.md).

## Tech stack

| | Shared | Android | iOS |
|---|---|---|---|
| **Language and UI** | Kotlin Multiplatform | Jetpack Compose, Material 3 | Swift, SwiftUI |
| **Async** | Coroutines, Flow | | Flow bridged to Swift with SKIE |
| **Dependency injection** | Koin | Koin | Koin, through a small bridge |
| **Data** | Room, Ktor, kotlinx.serialization | OkHttp engine, Coil | Darwin engine |
| **Maps and location** | Google Directions API | Google Maps SDK, Fused Location Provider | Google Maps SDK, Core Location |
| **Background tracking** | | Foreground service | Live Activity (ActivityKit) |
| **Crash reports** | | Firebase Crashlytics | Firebase Crashlytics |
| **Static analysis** | detekt | detekt, Android Lint | SwiftLint |

## Tests and coverage

Logic is tested with `kotlin.test` and hand-written fakes, Android screens with Compose UI tests, and iOS with XCTest and XCUITest.

- **Before every push**, the local gate runs the tests, builds and UI tests that the change can affect.
- **On GitHub**, every pull request gets the repository checks. The Android and iOS builds and unit tests run after the merge to `main`, for the platforms the change can affect, and on the pull request of an epic.

The build fails when line coverage drops below these minimums, and a minimum can only go up.

<!-- coverage:start. scripts/check-kover-floors.sh (gate and CI) fails when a number here differs from config/*-floors.properties. -->

| Kotlin module | At least | Swift package | At least |
|---|---|---|---|
| `domain` | 97 % | `DesignSystem` | 98 % |
| `data` | 92 % | `History` | 98 % |
| `shared` | 99 % | `Route` | 93 % |
| `feature-route` | 96 % | `Tracking` | 89 % |
| `feature-tracking` | 96 % | | |
| `feature-history` | 91 % | | |
| `app` | 92 % | | |
| `core-ui` | 83 % | | |

<!-- coverage:end -->

The Swift numbers count the logic files; the SwiftUI view files are left to the UI tests.

```bash
./gradlew allTests test              # Kotlin tests, shared and Android
./gradlew lint detekt detektTyped    # Android Lint and detekt
cd iosApp && swiftlint lint --strict # SwiftLint
```

## Setup

Both apps need Google API keys. Start with a clone:

```bash
git clone https://github.com/ali-roozbahani/TrailMetrics.git
```

### Android

1. Add these lines to `local.properties` in the project root (git-ignored; Android Studio creates it with the SDK path):
   ```properties
   MAPS_API_KEY=YOUR_GOOGLE_MAPS_API_KEY
   DIRECTIONS_API_KEY=YOUR_GOOGLE_DIRECTIONS_API_KEY
   ANDROID_CERT_SHA1=YOUR_DEBUG_SHA1_FINGERPRINT
   ```
   `DIRECTIONS_API_KEY` serves both apps. `ANDROID_CERT_SHA1` is the SHA-1 of the debug certificate; a directions key restricted to Android apps refuses requests without the right one.
2. Open the project in Android Studio and let Gradle sync.
3. Run `androidApp:app` on a device or emulator with Google Play services (Android 8.0, API 26, or later).

### iOS

1. You need a Mac with Xcode, and the `local.properties` from above.
2. Create `iosApp/TrailMetrics/Secrets.xcconfig` (git-ignored) from the template:
   ```bash
   cp iosApp/TrailMetrics/Secrets.xcconfig.example iosApp/TrailMetrics/Secrets.xcconfig
   ```
   and fill in your iOS Google Maps key:
   ```
   GMS_API_KEY = YOUR_IOS_MAPS_API_KEY
   INFOPLIST_KEY_GMSApiKey = $(GMS_API_KEY)
   ```
3. Build the shared framework once, before the first open:
   ```bash
   ./gradlew :shared:assembleTrailMetricsSharedDebugXCFramework
   ```
4. Open `iosApp/TrailMetrics.xcodeproj` and run the `TrailMetrics` scheme (iOS 26.5 or later). It rebuilds the framework by itself when the shared code changed.

To see a tracked route without walking it, use [`scripts/simulate-route.sh`](scripts/simulate-route.sh). Separate keys per platform and release builds are described in [`docs/release/`](docs/release/), optional crash reporting in [`docs/release/crash-reporting.md`](docs/release/crash-reporting.md).

## Links

- [Roadmap](docs/roadmap.md): what is done and what comes next
- [Learnings](LEARNINGS.md): technical problems met on the way, and their solutions
- [Skills](.claude/skills/): the rules the agent works by
- [Performance](docs/performance/README.md): what is measured, and how

## License

MIT, see [LICENSE](LICENSE).
