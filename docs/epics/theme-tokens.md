# Epic: The themes follow design/tokens.json, with a theme the user can switch

- **Slug:** theme-tokens
- **Integration branch:** feature/epic/theme-tokens
- **Goal:** Both apps take their colors, type, spacing and radii from `design/tokens.json`, in a light and a dark theme, and the user
  chooses System, Light or Dark in the profile sheet. The choice is saved on the device, starts as System and applies to every screen and
  to the maps. A check fails when a color in the code differs from `design/tokens.json`.
- **Out of scope:** any layout change; the new Route layout (a separate later epic that depends on this one); the rest of the profile
  sheet's redesign (title, field, button places); the streak; new icons and pins; any file under `design/` (an agent never edits one);
  Material You dynamic color.
- **Approved by:** the owner, 2026-12-12, by merging the PR that adds this plan (`/docs/epics/` is a protected path). O1 to O15 are the owner's
  decisions of that day; D1 to D7 are approved with the plan.
- **Status:** done (all six subtasks merged into the integration branch, 2026-12-12).
- **Source:** the owner's task of 2026-12-12.

## Why an epic

The theme choice is a setting in the shared layer, and both apps read it. After the shared contract and one design-system subtask per
platform, the Android and iOS screens have disjoint paths and run in parallel. `main` should not hold a platform whose screens are half on the
old palette, nor a setting that only one app shows.

## Design

| Subtask | Design |
|---|---|
| S1 | no design (no UI) |
| S2, S3 | `design/tokens.json`; no state |
| S4, S5: the Appearance selector | `design/route/spec.md#route.profile-settings` (the selector only) |
| S4, S5: pins and the route line on the Route map | `design/route/spec.md#route.placing`, `design/route/spec.md#route.routed` (colors only), and "Edge cases", dark theme |
| S4, S5: Tracking, History, Details, the rest of Route | no design: token roles on today's layout |
| S6 | no design (tooling) |

## What the code does today (read on 2026-12-12)

- **Android theme** (`androidApp/core-ui/.../designsystem/theme/`): `Color.kt` has six colors. `Theme.kt` sets 7 roles of the light and the
  dark scheme and leaves the rest to Material's baseline palette. It follows the system theme, and has a `dynamicColor` parameter that nobody
  sets. `Type.kt` sets `bodyLarge` only.
- **Android screens** read `MaterialTheme.colorScheme`, with three exceptions: `RouteScreen.kt` uses `TrailRed` for the waypoint pin,
  `CurrentLocationMarker.kt` uses `Color.White`, and `StartFinishMarker.kt` uses Google's `HUE_GREEN`. The Pause button on Tracking uses `tertiary`,
  which is amber today and teal in the tokens.
- **Android window:** `themes.xml` has one style, `android:Theme.Material.Light.NoActionBar`, and `MainActivity` calls `enableEdgeToEdge()` without
  arguments, so the system bar icons follow the system theme, not the app's.
- **iOS** (`iosApp/Packages/DesignSystem`): three fixed colors, `trailGreen`, `trailRed` and `trailAmber`, the same in light and dark. The screens
  also use system colors and materials (`.thinMaterial`, `.secondarySystemBackground`, `.secondary`, `.systemGreen`, `.systemRed`), and
  `DetailsView.swift` draws its back button in `Color.black`. Text uses system text styles already.
- **iOS maps** set `UIColor(Color.trailGreen)` on polylines and markers when they are created. `TrackingMapView` caches its location dot in a
  `static let`, so neither follows a theme change while the map is shown.
- **The Live Activity** (`iosApp/TrackingWidget/`) links DesignSystem and uses `.red` for Stop.
- **The profile sheet:** Android `UserProfileBottomSheet` in `RouteScreen.kt`, iOS `UserProfileSheet.swift`. Save is enabled for a valid weight only.
  `UserProfile` holds the weight alone.
- **Storage:** `KeyValueStorage` (`SharedPreferences`, `NSUserDefaults`) reads and writes strings synchronously. `UserProfileRepositoryImpl` uses it on
  the I/O dispatcher. Nothing in the app observes a setting.

### What the libraries offer (checked in the versions the app uses)

- Material 3 1.4.0 has a role for every Material color in `tokens.json` (33). The tokens' other five, `warning`, `on-warning`,
  `warning-container`, `on-warning-container` and `waypoint`, are not Material roles and need a place of their own (D2).
- maps-compose 8.3.0: `GoogleMap` has the parameter `mapColorScheme` (`ComposeMapColorScheme.LIGHT`, `DARK`, `FOLLOW_SYSTEM`).
- Maps SDK for iOS: `GMSMapView.overrideUserInterfaceStyle`, which its header documents for the normal map type.

## Decisions

The owner's, of 2026-12-12, not open:

- **O1.** Android gets the full Material 3 light and dark `ColorScheme` from `tokens.json`, the five custom roles, the type scale (Roboto) and the spacing
  and radius constants. `TrailGreen`, `TrailBlue`, `TrailRed` and `TrailAmber` are replaced by token roles.
- **O2.** iOS gets one color asset per role with a light and a dark variant, the spacing and radius constants, and a mapping of the type scale to system
  text styles (O7).
- **O3.** A drift check compares the code's color values with `tokens.json` in the tooling checks. The same change makes `design/tokens.json` a heavy path
  in `scripts/classify-changes.sh`.
- **O4.** System, Light or Dark, saved on the device, default System, applied across the app, chosen in the existing profile sheet.
- **O5.** The maps use Google's dark style in the dark theme.
- **O6.** Every screen gets the new colors through the tokens. No layout changes.

The owner's answers of 2026-12-12 to the nine questions this plan asked (Q1 to Q9 in its first version, in this order), each as the plan
recommended, not open:

- **O7. The type scale on iOS.** `spec.md` has no mapping to system text styles (it says "SF Pro with Dynamic Type" and that sizes are pt on iOS), so this table is the mapping
  (nearest system style at the default text size; weight as in the tokens).

  | Token | System style | Token | System style |
  |---|---|---|---|
  | `display-large`, `-medium`, `-small` | `largeTitle` | `body-large` | `body` |
  | `headline-large` | `largeTitle` | `body-medium` | `subheadline` |
  | `headline-medium` | `title` | `body-small` | `caption` |
  | `headline-small`, `title-large` | `title2` | `label-large` | `subheadline`, medium |
  | `title-medium` | `headline` | `label-medium` | `caption`, medium |
  | `title-small` | `subheadline`, medium | `label-small` | `caption2`, medium |

  The sizes are then Apple's, not the token's (17 pt for the 16 of `body-large`), and the three display styles share one.
- **O8. Fifteen Material roles have no token and stay unset:** `surfaceTint`, `surfaceBright`, `surfaceDim` and the twelve "fixed" roles. `surfaceTint` then becomes `primary` and the
  others keep Material's baseline colors, which are not this palette. No screen uses them today. A comment in `Theme.kt` names them, and the drift check fails when app code
  reads one.
- **O9. Roboto on Android** is `FontFamily.Default`, with no font file in the app. It is Roboto on most devices; some makers replace it.
- **O10. The Pause button** uses `warning` and `on-warning`, which the tokens derive from the old amber. It is amber today through `tertiary`, which the tokens make teal and reserve for
  charts.
- **O11. When a chosen theme applies, and when Save is enabled in the sheet.** Replaced by the owner on 2026-12-12, after the epic. What holds now: choosing a theme stores it and applies it at once,
  with the sheet open. Save and Cancel concern the weight only: Save is enabled exactly when the weight is valid, and closing the sheet without Save discards an unsaved weight and keeps the chosen
  theme. When the theme cannot be stored, the previous one stays and the sheet shows an error line.
  The replaced decision, which the epic was built to: the theme applied on Save, and Save was also enabled when the weight field was empty and the theme was changed; it then saved the theme alone.
- **O12. The height of the Appearance selector.** It is drawn as designed (`index.html`: 40 dp tall on Android, 44 pt in all on iOS with 36 pt segments), and each segment gets a touch area of 48 dp and
  44 pt, as `tokens.json` and the `tm-design` skill ask.
- **O13. iOS materials and system colors** are replaced by the tokens too, the translucent `.thinMaterial` panels included: panels `surface-container`, cards and placeholders the
  `surface-container` family, round buttons `surface`, secondary text `on-surface-variant`. The panels are then opaque, as `spec.md` draws the Route panel.
- **O14. White on the map.** The white outline of the pins (spec) and of the location dot has no token, and `on-primary` is dark green in the dark theme. It is one named constant per
  platform in the design system, listed in the drift check as the only allowed literal.
- **O15. Places the app's choice does not reach.** The Live Activity runs in a system process, and saved map images are pictures. The Live Activity uses the token colors and follows the
  system theme; a saved map image keeps the theme it was taken in, also in the History list.

The agent's, which follow from them. The owner approves them with the plan or writes the change next to the number:

- **D1. The setting is its own repository, not a field of `UserProfile`.** The stored profile needs a weight, and a user without one must be able to choose a
  theme. `domain` gets `ThemeMode` (`System`, `Light`, `Dark`) and `ThemeModeRepository` with `themeMode: StateFlow<ThemeMode?>` (`null` until the first
  read is done) and `suspend fun setThemeMode(mode)`. A stored value that cannot be read counts as `System` and is logged. Names are provisional.
- **D2. The five custom roles on Android** are a `TrailColors` class in a `CompositionLocal`, read as `MaterialTheme.trailColors`. On iOS every role is a static
  member of one type, `TrailColor`, because a `Color.primary` of our own would collide with SwiftUI's.
- **D3. No flash of the wrong theme at launch.** The first frame waits for `themeMode`. The read is warmed up where the profile's is (`WarmUp.kt`), never done
  on the main thread. The window background gets a night variant. The app's own choice can still differ from the system's at that moment, so the window
  background may be the system's for the time before the first frame. The library that would fix it on API 26 to 30, AppCompat, is a new dependency and is not
  added.
- **D4. The system bars follow the app's theme.** Android calls `enableEdgeToEdge` with bar styles for the effective theme, again on every change. iOS sets the theme
  at the root, so that sheets and alerts follow it too.
- **D5. Map content follows a theme change while the map is shown:** the map's style, the route and travel lines, the pins and the location dot, on both
  platforms. The camera and the plan do not change.
- **D6. The drift check reads text, builds nothing.** `scripts/check-design-tokens.sh` compares `Color.kt`, `Theme.kt` and the iOS asset catalog with `tokens.json`: a missing role, an
  extra role and a different value fail, in either theme. Its self-test is in the tooling list.
- **D7. `dynamicColor` is removed.** Nobody sets it, and it would bypass the tokens.

## Subtasks

```yaml
- id: S1
  title: Add the theme setting to the shared layer
  branch: feature/theme-tokens-setting
  skills: [tm-kmp-shared, tm-testing, tm-robustness]
  depends_on: []
  gate_with: []
  duties: []
  allowed_paths:
    - domain/src/commonMain/kotlin/dev/roozbahani/trailmetrics/domain/model/ThemeMode.kt
    - domain/src/commonMain/kotlin/dev/roozbahani/trailmetrics/domain/repository/ThemeModeRepository.kt
    - data/src/commonMain/kotlin/dev/roozbahani/trailmetrics/data/settings/**
    - data/src/commonMain/kotlin/dev/roozbahani/trailmetrics/data/di/**
    - data/src/commonTest/kotlin/dev/roozbahani/trailmetrics/data/settings/**
    - data/src/androidHostTest/kotlin/dev/roozbahani/trailmetrics/data/settings/**
    - data/src/iosTest/kotlin/dev/roozbahani/trailmetrics/data/settings/**
    - shared/src/commonMain/kotlin/dev/roozbahani/trailmetrics/shared/di/KoinInit.kt
    - shared/src/iosMain/kotlin/dev/roozbahani/trailmetrics/shared/di/KoinHelper.kt
    - shared/src/commonTest/kotlin/dev/roozbahani/trailmetrics/shared/di/KoinGraphCheck.kt
    - shared/src/androidHostTest/kotlin/dev/roozbahani/trailmetrics/shared/di/KoinGraphAndroidTest.kt
    - shared/src/iosTest/kotlin/dev/roozbahani/trailmetrics/shared/di/KoinGraphIosTest.kt
    - shared-uitest/src/**
    - config/swift-api/**
  design: "no design"
  acceptance:
    - ThemeMode and ThemeModeRepository are pure domain types (D1); themeMode is null until the first read is done, then System when nothing is stored.
    - A chosen mode is stored through KeyValueStorage on the I/O dispatcher and read again by a new repository instance; an unknown stored value is System and is logged.
    - A failed write leaves themeMode at the stored value and reaches the caller.
    - The stored user profile and its key are unchanged.
    - Bound in Koin; KoinHelper has a getter; the Swift API dump is updated; the iOS UI-test seam binds an in-memory one.
  tier2: none, no UI yet

- id: S2
  title: Build the Android theme from the tokens
  branch: feature/theme-tokens-android-theme
  skills: [tm-design, tm-android, tm-testing, tm-robustness]
  depends_on: []
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/core-ui/src/main/kotlin/dev/roozbahani/trailmetrics/core/designsystem/theme/**
    - androidApp/core-ui/src/test/kotlin/dev/roozbahani/trailmetrics/core/designsystem/theme/**
    - androidApp/core-ui/README.md
    - androidApp/feature-route/src/main/kotlin/dev/roozbahani/trailmetrics/feature/route/RouteScreen.kt
    - config/kover-floors.properties
  design: "design/tokens.json; no state"
  acceptance:
    - The light and dark ColorScheme set all 33 Material roles of tokens.json; trailColors has the five custom roles (D2).
    - Typography sets all 15 styles of tokens.json; the spacing and radius tokens are constants with the token's name.
    - TrailGreen, TrailGreenLight, TrailBlue, TrailBlueLight, TrailRed, TrailAmber and dynamicColor are gone; RouteScreen.kt changes only the waypoint pin's color, to waypoint.
    - A test asserts that each Material role of both schemes equals its named color and that no role with a token is left at Material's baseline.
  tier2: the theme tests (provisional name ThemeTokensTest)

- id: S3
  title: Build the iOS design system from the tokens
  branch: feature/theme-tokens-ios-design-system
  skills: [tm-design, tm-ios, tm-testing, tm-robustness]
  depends_on: []
  gate_with: []
  duties: []
  allowed_paths:
    - iosApp/Packages/DesignSystem/**
    - config/ios-package-coverage-floors.properties
  design: "design/tokens.json; no state"
  acceptance:
    - One color asset per color token with a light and a dark variant, reached as TrailColor.<role> (D2).
    - The spacing and radius constants, and the text styles of O7.
    - A package test resolves every role in light and in dark and finds an asset for each.
    - trailGreen, trailRed and trailAmber stay until S5 has moved their callers; the package still depends on nothing.
  tier2: the package tests (provisional name TrailColorTests)

- id: S4
  title: Move the Android screens and maps to the tokens and add the theme choice
  branch: feature/theme-tokens-android-screens
  skills: [tm-design, tm-android, tm-testing, tm-robustness]
  depends_on: [S1, S2]
  gate_with: []
  duties:
    - the system bar icons and the window background follow the app's theme, not only the system's
  allowed_paths:
    - androidApp/app/src/**
    - androidApp/core-ui/src/main/kotlin/dev/roozbahani/trailmetrics/core/map/**
    - androidApp/core-ui/src/main/kotlin/dev/roozbahani/trailmetrics/core/designsystem/component/**
    - androidApp/core-ui/src/test/kotlin/dev/roozbahani/trailmetrics/core/map/**
    - androidApp/core-testing/src/main/**
    - androidApp/feature-route/src/**
    - androidApp/feature-tracking/src/**
    - androidApp/feature-history/src/**
    # S1's tests do not raise the floors of S1's modules in S1, because S2 owns this file in wave 1.
    # S4 raises them: for S1's modules (domain, data, shared) as well as for its own.
    - config/kover-floors.properties
  design: "design/route/spec.md#route.profile-settings (the selector), #route.placing and #route.routed (map colors); Tracking, History, Details: no design"
  acceptance:
    - The profile sheet has the Appearance selector (System, Light, Dark) with the saved choice selected; the choice applies and is stored at once, without Save (O11 as replaced on 2026-12-12, O12).
    - The choice applies to every screen at once, survives a restart, and System follows a change of the system theme.
    - The map uses the dark style in the dark theme, and lines, pins and the location dot change with the theme while the map is shown (D5).
    - The launch follows D3, and the system bars follow D4.
    - No color literal outside core-ui; the Pause button uses the roles of O10.
    - The Kover floors of S1's modules and of S4's own are raised where the coverage measured after both subtasks allows it (the ratchet of tm-pr-workflow).
    - No layout change apart from the selector.
  tier2: Robolectric tests of the sheet, the theme at the root and the map's color scheme; human check, the launch and the dark map on a device (no test observes the window before the first frame or Google's map tiles)

- id: S5
  title: Move the iOS screens, maps and Live Activity to the tokens and add the theme choice
  branch: feature/theme-tokens-ios-screens
  skills: [tm-design, tm-ios, tm-testing, tm-robustness]
  depends_on: [S1, S3]
  gate_with: []
  duties:
    - map lines, pins and the cached location dot are drawn again when the theme changes
  allowed_paths:
    - iosApp/Packages/Route/Sources/**
    - iosApp/Packages/Route/Tests/**
    - iosApp/Packages/Tracking/Sources/**
    - iosApp/Packages/Tracking/Tests/**
    - iosApp/Packages/History/Sources/**
    - iosApp/Packages/History/Tests/**
    - iosApp/Packages/TestSupport/Sources/**
    - iosApp/Packages/DesignSystem/Sources/DesignSystem/Color+TrailMetrics.swift
    - iosApp/TrailMetrics/**
    - iosApp/TrackingWidget/**
    - iosApp/TrailMetricsUITests/**
    - config/ios-package-coverage-floors.properties
  design: "design/route/spec.md#route.profile-settings (the selector), #route.placing and #route.routed (map colors); Tracking, History, Details, Live Activity: no design"
  acceptance:
    - The profile sheet has the Appearance selector with the saved choice selected; the choice applies and is stored at once, without Save (O11 as replaced on 2026-12-12, O12).
    - The choice applies to every tab, sheet and alert at once, also back to System from Light or Dark, and survives a restart.
    - The map uses the dark style in the dark theme, and lines, pins and the location dot change with the theme while the map is shown (D5).
    - trailGreen, trailRed and trailAmber are deleted; no color literal, system color or material is left outside DesignSystem (O13, O14); the app's AccentColor is primary.
    - No layout change apart from the selector.
  tier2: a UI test that chooses Dark in the sheet, relaunches and finds it selected, the accessibility audit of the sheet, and the package tests; human check, the dark map and the Live Activity on a device (no test observes Google's map tiles or the system's drawing of the Live Activity)

- id: S6
  title: Check the code's colors against design/tokens.json
  branch: chore/theme-tokens-drift-check
  skills: [tm-design, tm-pr-workflow]
  depends_on: [S2, S3]
  gate_with: []
  duties: []
  allowed_paths:
    - scripts/check-design-tokens.sh
    - scripts/check-design-tokens.py
    - scripts/check-design-tokens-fixtures/**
    - scripts/README.md
    - scripts/checks/self-tests-tooling.list
    - scripts/pre-push-check.sh
    - scripts/classify-changes.sh
    - scripts/classify-changes-fixtures/**
    - .github/workflows/ci.yml
    - .github/CODEOWNERS
  design: "no design"
  acceptance:
    - The check passes on S2's and S3's colors and fails on a changed value, a missing role and an extra role, on each platform and in each theme (fixtures).
    - It also fails when app code reads a role of O8.
    - It runs in the gate and in CI's tooling job, also for a light diff, and its self-test is in the tooling list.
    - design/tokens.json is a heavy path; design/route/** stays light; the classifier's design fixtures say so.
  tier2: none, tooling only
```

## Waves

- Wave 1: S1 ∥ S2 ∥ S3 (disjoint: the shared layer; `core-ui`'s theme and one line of `RouteScreen.kt`; the DesignSystem package).
- Wave 2: S4 ∥ S5 ∥ S6 (disjoint: `androidApp/` and the Kover floors; `iosApp/` and the iOS coverage floors; `scripts/` and `.github/`). `.github/`, `scripts/` and `config/swift-api/` hold protected paths, which this plan names
  for S1 and S6.

Between the waves the integration branch holds screens on the new Android scheme with a teal Pause button. It is not pushed, and no test asserts it.

## Responsibilities moved

- **Responsibility:** the decision between light and dark (old owner: the system, read by each platform's theme; new owner: the app's root, from `ThemeModeRepository`; S4, S5)
- **1. Lifetime.** The repository lives as long as the process and holds one value. Nothing clears it: choosing a theme writes it, a restart reads it -> S1's repository tests.
- **2. Ordering and timing.** The system's theme is known before the first frame, the stored one only after a read -> the root waits for the first value (D3) -> S4: a Robolectric
  test with a gated repository; S5: a test of the root's model; cold start measured before and after by `docs/performance/android-cold-start.md` and `docs/performance/ios-cold-start.md`.
- **3. External resources.** None is opened. System bars and the window background (Android) follow the effective theme on every change -> S4 -> a Robolectric test of the bar
  appearance; the window before the first frame is a human check.
- **4. Threads and contexts.** The read and the write run on the I/O dispatcher, the theme is applied on the main thread -> S1's tests with a test dispatcher.
- **5. Exit paths.** Cancel and a dismissed sheet keep the theme the user chose (O11 as replaced on 2026-12-12; before, they left the theme as it was); a failed write shows an error line in the sheet and
  leaves the theme as it was -> S4 and S5: sheet tests.

## Existing tests and what the epic does to them

Searched on 2026-12-12 in every module and package for color names, `colorScheme`, `UIColor`, pixel reads (`captureToImage`, `toPixelMap`), contrast, dark mode and the
profile sheet.

- **No test asserts a color, and the repository has no screenshot comparison tests.** The word "snapshot" in test names means the saved map image
  (`TrackingScreenSnapshotTest`, `MapSnapshotSaverTest`, `MapSnapshotWriterTests`, `HistoryRowSnapshotUITests`), and those tests check that a file is written, its size
  and that a row shows it: kept.
- **The profile sheet, Android** (`RouteScreenTest`): `the profile sheet's Save is disabled for an empty, non-numeric, zero or negative weight` and
  `the profile sheet saves a valid weight once and closes`: kept, because the theme is not changed in them.
- **The profile sheet, iOS** (`PrivacyPolicyLinkUITests`): finds the sheet by its title "User Profile" and taps "Privacy Policy": kept. The selector makes the sheet longer, so the link must
  stay reachable without scrolling or the test scrolls to it.
- **`AccessibilityAuditUITests`** checks touch areas and descriptions on the main screens: kept. S5 adds the open profile sheet to it. It does not check contrast.
- **Map tests** (`DetailsScreenMapTest` and the others over `FakeGoogleMap`, `RouteMapChangesTests`, `TrackingMapChangesTests`) check points, lines and what changed:
  kept. S4 extends the fake where the dark style needs it.
- **Tests that start the whole app or a root view** (the Android `androidTest` classes, `RecreatedTrackingScreenTest`, all iOS UI tests) now wait for the theme's first value: kept, and a failure there
  is a defect of D3.
- **`UiTestEntryTest` and the Koin graph tests** get the new binding: changed by S1.
- **Classifier fixtures:** `light-design-files`, `ui-scope-design-none` and `ci-platform-design-is-none` name `design/tokens.json`, and `full-design-with-android` expects it not to be listed as
  a reason: changed by S6, because the file becomes heavy.

## Acceptance coverage

| Goal criterion | Subtask | Check that proves it |
|---|---|---|
| Colors, type, spacing and radii come from the tokens | S2, S3, S4, S5 | the theme tests, the package tests; for colors also the drift check |
| The user chooses System, Light or Dark | S4, S5 | the sheet tests on both platforms |
| The choice is saved, default System | S1 | the repository tests |
| It applies to every screen and the maps | S4, S5 | the root and map tests; the dark map tiles by the final human check |
| A color that differs from the tokens fails a check | S6 | the check's fixtures |

## Re-plan trigger

- A token cannot be mapped, or a library version lacks a role or a dark map style that this plan says it has: stop and report.
- Waiting for the first theme value makes the cold start measurably slower on either platform: stop, with the numbers.
- Applying System after Light or Dark does not reach an open sheet or the map on iOS: stop, with what was measured.
- A text or a control becomes unreadable with the token roles and the fix needs a new color: stop. An agent does not change `design/`.

## Epic-level Tier 2

- Automated: choose Dark, relaunch, every screen opens, on both platforms (the suites' theme tests and the iOS UI test of S5).
- Human, the final smoke check, on one device per platform: with the system in light, choose Dark; look at Route, Tracking, History, Details, the sheet, the
  map and the system bars; restart and watch the first second; choose System again; on iOS also look at the Live Activity. Reason: no test observes Google's map tiles, the window before
  the first frame or the Live Activity's drawing.
