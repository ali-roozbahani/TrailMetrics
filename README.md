# TrailMetrics

![CI](https://github.com/ali-roozbahani/TrailMetrics/actions/workflows/ci.yml/badge.svg)

A cross-platform (Android + iOS) app for tracking outdoor activities (running, cycling, walking) in real time — built with Kotlin Multiplatform, Jetpack Compose, and SwiftUI as a portfolio project.

<!-- SCREENSHOTS: one row per platform, one column per feature — spans the full README width
     instead of stacking two tall phone screenshots on top of each other per cell. -->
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

---

## Overview

TrailMetrics lets a user plan a route by tapping waypoints on a map, start a live GPS-tracked activity session (running, cycling, or walking), and see real-time metrics — distance, elapsed time, speed, and calories burned — while the route is followed. A saved session is kept with a map snapshot and viewable later in an activity history, with a detail view comparing the planned route against the actual GPS path. Both platforms also support a Live Activity / persistent tracking notification with a Stop control, and deleting a saved activity from either the history list or its detail view.

The project started as an Android-only app and was migrated to Kotlin Multiplatform, sharing business logic, persistence, networking, and navigation identity between a Jetpack Compose Android app and a native SwiftUI iOS app — while keeping the UI layer 100% native per platform (see [`docs/architecture/ADR-001-no-compose-multiplatform.md`](docs/architecture/ADR-001-no-compose-multiplatform.md) for why).

It doubles as a hands-on space to practice and demonstrate production-grade patterns on both platforms: strict Clean Architecture with a framework-free domain layer, a Foreground Service–backed tracking pipeline (with an iOS Live Activity counterpart), structured concurrency with Kotlin Flow, Room persistence shared across platforms, Koin dependency injection with a cross-platform composition root, and a fully modular, statically-analyzed, CI-enforced codebase.

**Core features (feature-complete on both Android and iOS):**
- Interactive route planning on a map with waypoint tapping and closed-route generation (Google Directions API)
- Live GPS tracking with a background-location pipeline and a Start / Pause / Resume / Stop session state machine: recording starts when the tracking screen opens, and Stop pauses and asks whether to save, resume or discard
- Real-time distance, elapsed time, speed, and MET-based calorie estimation
- Per-user profile (weight) and activity-type selection feeding into the calorie calculation
- Robust route-progress tracking on closed-loop routes (windowed nearest-point search)
- Activity history persisted with Room: list view with map-snapshot thumbnails, detail view with an interactive planned-vs-actual route map
- Delete an activity from the history list or its detail view, with confirmation and cleanup of its saved map snapshot
- Live tracking status while backgrounded: an Android foreground-service notification and an iOS ActivityKit Live Activity (Lock Screen + Dynamic Island), each with a Stop control, which pauses the session and opens the app with the same question, and tap-to-return-to-app
- Cross-platform navigation identity (`AppRoute`) shared between Android's Navigation Compose and iOS's `NavigationStack`

---

## Architecture

TrailMetrics follows **Clean Architecture** with strict dependency inversion. The `domain` module has **zero Android or iOS dependencies** and is pure, testable Kotlin. Business logic, persistence, and navigation identity live in Kotlin Multiplatform modules shared by both platforms; UI is implemented natively per platform.

**The full architecture — module graph, platform strategy, dependency injection, navigation, and the reasoning behind each decision — is documented in [`docs/architecture/OVERVIEW.md`](docs/architecture/OVERVIEW.md).** That document, its linked ADRs (Architecture Decision Records), and each module's own `README.md` are the source of truth; what follows here is a summary.

```
domain/               → pure Kotlin: models, use cases, repository interfaces. Zero platform dependency
data/                 → KMP: repository implementations, Room, Ktor, platform-specific location/tracking via expect/actual
core/                 → KMP, commonMain only: AppRoute (navigation identity), RouteUiError (error classification)
shared/               → KMP umbrella module: Koin composition root, XCFramework export for iOS
shared-uitest/        → test-only: builds a variant of the shared XCFramework with the iOS UI-test seam (fakes); only UI-test builds link it

androidApp/
  app/                 → Android composition root: NavHost, Application class, Koin wiring
  feature-route/       → route planning screen (map, waypoints, activity selection)
  feature-tracking/    → live tracking screen (start/pause/resume/stop, metrics, map snapshot capture)
  feature-history/     → activity history list and detail screens
  core-ui/             → Compose design system + Google Maps Compose components (Android-only, see ADR-003)

iosApp/
  TrailMetrics.xcodeproj → iOS composition root: SwiftUI App struct, Koin init
  TrackingWidget/         → native widget extension: ActivityKit Live Activity (Lock Screen + Dynamic Island)
  Packages/SharedKit      → thin Swift Package wrapping the shared XCFramework
  Packages/DesignSystem   → shared SwiftUI colors/design tokens used across feature packages
  Packages/<Feature>      → one local Swift Package per feature (Route, Tracking, History)
```

### Notable engineering decisions

- **State vs. event separation** — `StateFlow`/`@Published` for persistent UI state; one-shot navigation/permission/error events go through a `Channel` (Android) or are handled explicitly in the ViewModel (iOS), so a stale event can never accidentally replay.
- **Domain purity via interfaces** — `TrackingSessionManager` depends only on `Clock`, `Logger`, `TrackingServiceLauncher`, and `LocationRepository` — all interfaces defined in `domain`, implemented per-platform in `data`. This keeps orchestration logic testable without mocking any platform framework.
- **Windowed route-progress search** — a naive "nearest point on route" search jumps backward on closed-loop routes when the path crosses near itself. Solved with a `searchWindow` parameter bounding the search to a range ahead of the last known position.
- **Stop asks, it never decides** — Stop (the button, Back, the notification or the Live Activity) only pauses the session and opens a sheet with Save, Resume and Discard. Only an explicit Save there, or Finish after a completed planned route, triggers `SaveActivityUseCase`. A stopped session can be saved from 200 m on, a completed planned route at any distance. So no abandoned session is silently persisted, and no recording is lost to one tap.
- **Shared navigation identity, native navigation mechanics** — `AppRoute` (a plain `@Serializable` sealed interface in `core`) is the single source of truth for what screens exist; each platform wires it into its own idiomatic navigation API (Navigation Compose's type-safe `composable<T>()` on Android, `NavigationStack`/`NavigationPath` on iOS via SKIE's Swift enum export) rather than sharing a navigation framework itself.
- **`core` (KMP) vs. `core-ui` (Android-only) are deliberately separate modules** — the Compose compiler Gradle plugin instruments every Kotlin compilation in a module it's applied to, including iOS targets, so Compose code cannot coexist with an iOS target in the same module. See [`ADR-003-core-ui-split.md`](docs/architecture/ADR-003-core-ui-split.md).
- **Testing strategy** — pure domain logic uses `kotlin.test` with hand-written fakes (Kotlin/Native has no reflection, so no MockK in shared modules); Robolectric runs the tests that need the Android framework, and each module's `build.gradle.kts` is the source of truth for which modules use it; HTTP-level repository tests run in shared `commonTest` against a Ktor `MockEngine`. See [`domain/README.md`](domain/README.md) and [`data/README.md`](data/README.md).

---

## AI-assisted development

This project is developed with an AI coding agent (Claude, via Claude Code) as a core part of the workflow, not an ad-hoc add-on — and it's set up deliberately to keep that assistance safe, reviewable, and drift-resistant:

- **`docs/architecture/`** — the module graph, platform strategy, and every non-obvious architectural decision, written as ADRs with their reasoning, not just their conclusion.
- **`.claude/skills/`** — the coding standards and agent workflow, as Claude Code Skills, one folder per skill; the "Skills" list in `CLAUDE.md` says which task loads which. The coding-standard skills hold the naming, dependency, API-usage, robustness and testing rules for each layer and platform, most of which are **enforced by tooling** (Detekt for Kotlin, SwiftLint for Swift — both run in CI), not left to convention alone. The workflow skills are the standard process for delegating a feature or fix to a coding agent: what context it reads first, what it may not do unprompted (add a dependency, cross a module boundary, merge a PR that touches a protected path), how its output is reviewed before merging, how a run goes from a task to merged PRs, and how a large change is split across parallel agents.
- Every module has its own `README.md` describing its role and boundaries, so an agent (or a new contributor) can answer "does this belong here?" without guessing.

The goal is that anyone reading this repository — human or automated — can tell what's allowed to change, what isn't, and why, before writing a single line of code.

---

## Tech Stack

| Category | Choice |
|---|---|
| Language | Kotlin (shared + Android), Swift (iOS) |
| Cross-platform | Kotlin Multiplatform, Koin (shared DI), SKIE (Swift interop for Flow/coroutines) |
| UI | Jetpack Compose + Material 3 (Android), SwiftUI (iOS) |
| Architecture | Clean Architecture (domain / data / core / shared / feature separation) |
| Networking | Ktor (OkHttp engine on Android, Darwin on iOS) |
| Serialization | kotlinx.serialization |
| Maps & Location | Google Maps SDK (Android Compose + iOS via native Swift), Google Directions API, FusedLocationProviderClient / CoreLocation |
| Persistence | Room 3.x (KMP, shared between Android and iOS), SharedPreferences / NSUserDefaults for user profile |
| Image loading | Coil (Android) |
| Concurrency | Kotlin Coroutines & Flow |
| Crash reporting | Firebase Crashlytics (crashes, ANRs, non-fatals; no Analytics), from release builds only and only when the git-ignored Firebase config file is present |
| Live tracking UI | Android foreground service notification, iOS ActivityKit Live Activity (Lock Screen + Dynamic Island) |
| Testing | `kotlin.test` + hand-written fakes + Ktor `MockEngine` (shared), JUnit4 + `kotlin.test` + `kotlinx-coroutines-test` + hand-written fakes + Robolectric (Android-only: the tests that need the Android framework; each module's `build.gradle.kts` says which modules use it) |
| Static analysis | Detekt (`config/detekt/detekt.yml`), SwiftLint (`iosApp/.swiftlint.yml`), Android Lint |
| CI/CD | GitHub Actions — separate Android (`ubuntu-26.04`) and iOS (`macos-latest`) jobs on every PR and push to `main` |
| Build | Gradle Version Catalog (`libs.versions.toml`), Swift Package Manager (iOS local packages) |

---

## Setup

### Android
1. Clone the repository:
   ```bash
   git clone https://github.com/ali-roozbahani/TrailMetrics.git
   ```
2. Create a `local.properties` file in the project root (git-ignored) with:
   ```properties
   MAPS_API_KEY=YOUR_GOOGLE_MAPS_API_KEY
   DIRECTIONS_API_KEY=YOUR_GOOGLE_DIRECTIONS_API_KEY
   ANDROID_CERT_SHA1=YOUR_DEBUG_SHA1_FINGERPRINT
   ANDROID_CERT_SHA1_RELEASE=YOUR_PLAY_APP_SIGNING_SHA1_FINGERPRINT
   ```
   > Note: `ANDROID_CERT_SHA1` is the SHA-1 of the certificate that signs the build, with or without colons (the app removes them before sending it). A key with an Android-apps restriction refuses a request whose SHA-1 is not on the key (`REQUEST_DENIED`); the debug and benchmark builds send `ANDROID_CERT_SHA1`, the release build `ANDROID_CERT_SHA1_RELEASE`, which a debug setup can leave out (`docs/release/android-release-build.md`).
   >
   > `DIRECTIONS_API_KEY` is the key both platforms use when they have no key of their own — the Directions API call lives in the KMP `data` module, so the key is compiled into the Android app and baked into the `shared` XCFramework when it's built. It only needs to be set here, not in iOS's own config. For a distributed build each platform gets its own restricted key: add `DIRECTIONS_API_KEY_ANDROID` and `DIRECTIONS_API_KEY_IOS` to the same file; a platform whose key is missing uses `DIRECTIONS_API_KEY`. The keys' restrictions: `docs/release/ios-app-store.md`, section 6.
3. Optional, crash reporting: put the Firebase project's `google-services.json` in `androidApp/app/` (git-ignored). Without it the build only warns and Crashlytics stays off. With it only the release build reports; a debug build reports only with `-Ptrailmetrics.crashReportingInDebug=true` (for a manual check, never committed).
4. Open the project in Android Studio and let Gradle sync.
5. Run the `androidApp:app` configuration on a device or emulator with Google Play services (min SDK 26).

### iOS
1. Requires a Mac with Xcode installed.
2. Create `iosApp/TrailMetrics/Secrets.xcconfig` (git-ignored) from the provided template:
   ```bash
   cp iosApp/TrailMetrics/Secrets.xcconfig.example iosApp/TrailMetrics/Secrets.xcconfig
   ```
   and fill in your **iOS** Google Maps SDK key (a separate key from Android's `MAPS_API_KEY`, since each platform's native Maps SDK is configured independently):
   ```
   GMS_API_KEY = YOUR_IOS_MAPS_API_KEY
   INFOPLIST_KEY_GMSApiKey = $(GMS_API_KEY)
   ```
3. Optional, crash reporting: put the Firebase project's `GoogleService-Info.plist` in `iosApp/TrailMetrics/` (git-ignored). Without it Firebase is not configured and nothing is reported; with it a Release build reports and uploads its dSYM, and a Debug build reports only with the launch argument `-crashReportingInDebug` (for a manual check, never committed). Every Kotlin fatal crash shares the top frame `weakRefReadBarrier (.cold.1)` (the Kotlin terminate path), so Crashlytics groups them into one crash issue: triage from the non-fatal event the Kotlin hook records with `record(exceptionModel:)`, which is grouped by Kotlin exception type and frames (no custom key is set, because it is unverified that a custom key reaches disk before the abort).
4. Build the shared Kotlin framework once before first open (this is also where `DIRECTIONS_API_KEY_IOS`, or `DIRECTIONS_API_KEY` when it is missing, from `local.properties` gets picked up):
   ```bash
   ./gradlew :shared:assembleTrailMetricsSharedDebugXCFramework
   ```
5. Open `iosApp/TrailMetrics.xcodeproj` in Xcode. The shared `TrailMetrics` scheme rebuilds the shared framework automatically before each build (incrementally, only when `domain`/`data`/`core`/`shared`/`shared-uitest` Kotlin sources or the Gradle build files change, or the other variant of the framework is in place) through `scripts/build-kmp-framework.sh` — see `LEARNINGS.md` ("Xcode skipped the KMP build phase"). The same script can instead put a test-only variant of the framework at the same path (`--variant uitest`; built by `shared-uitest`, the framework plus the iOS UI-test seam, see [`ADR-002`](docs/architecture/ADR-002-shared-umbrella-module.md), "Amendment"). Normal Debug and Release builds never link it: the next normal run puts the production framework back.
   For a command-line build (the flags it needs, taken from CI), see `.claude/skills/tm-ios/build-and-schemes.md`, "Build integration".
6. Run on an iOS Simulator or device. The Live Activity requires a real device or a Simulator running iOS 16.1+; to exercise a full tracked route without walking it yourself, see `scripts/simulate-route.sh`.

---

## Testing & static analysis

```bash
# Shared Kotlin logic (runs on JVM, Android host, and iOS Simulator targets)
./gradlew :domain:allTests
./gradlew :data:allTests

# Android static analysis
./gradlew lint
./gradlew detekt detektTyped

# iOS static analysis
cd iosApp && swiftlint lint --strict
```

Both Android and iOS have their own CI job (`.github/workflows/ci.yml`) running lint/static-analysis, tests, and a full build on every pull request and push to `main`.

---

## Documentation

- [`docs/architecture/OVERVIEW.md`](docs/architecture/OVERVIEW.md) — module graph, platform strategy, DI, navigation
- [`docs/architecture/ADR-001-no-compose-multiplatform.md`](docs/architecture/ADR-001-no-compose-multiplatform.md), [`ADR-002-shared-umbrella-module.md`](docs/architecture/ADR-002-shared-umbrella-module.md), [`ADR-003-core-ui-split.md`](docs/architecture/ADR-003-core-ui-split.md)
- [`.claude/skills/`](.claude/skills/) — coding standards and agent workflow, one folder per skill (the "Skills" list in `CLAUDE.md` routes each task to its skill)
- [`LEARNINGS.md`](LEARNINGS.md) — chronological log of concrete technical gotchas hit during development
- Per-module `README.md` in `domain/`, `data/`, `core/`, `shared/`, `shared-uitest/`, `androidApp/core-ui/`

---

## Roadmap

- [x] **Phase 0–4** — Android app complete: project setup, map & route planning, live tracking, metrics, persistence & history
- [x] **KMP migration, Phase A–B** — `domain` and `data` converted to Kotlin Multiplatform
- [x] **KMP migration, Phase C** — `shared` umbrella module, XCFramework export, SKIE, Koin cross-platform composition root
- [x] **KMP migration, Phase D** — iOS app skeleton, SPM modularization, first feature (History) ported end-to-end
- [x] **KMP migration, Phase E–H** — shared `AppRoute` navigation identity, `androidApp` restructuring, `core`/`core-ui` split
- [x] **KMP migration, Phase I** — enforced coding standards (Detekt + SwiftLint), architecture documentation, dual-platform CI
- [x] iOS: Route feature
- [x] iOS: Tracking feature, including a native ActivityKit Live Activity (Lock Screen + Dynamic Island)
- [x] iOS: History and Activity Details, full parity with Android
- [x] Delete an activity (Android + iOS), from the history list and the detail view
- [x] iOS: cross-feature navigation, full app parity with Android
- [ ] Stretch goals (battery-aware location updates, Doze-mode resilience, Compose/SwiftUI UI tests)

---

## License

This project is licensed under the MIT License — see [LICENSE](LICENSE) for details.
