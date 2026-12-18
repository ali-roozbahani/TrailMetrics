# Epic: The Route screen matches its design on Android and iOS

- **Slug:** route-redesign
- **Integration branch:** feature/epic/route-redesign
- **Goal:** On both apps the Route screen works and looks as `design/route/spec.md` describes: no activity type is chosen
  until the user picks one; the type selector is always visible in the bottom panel, with a hint for each state; the user
  can start without a route; waypoints are added by a tap, with a dashed preview and numbered pins; the generating, routed
  (distance and estimated time) and error states are shown in the panel; a missing location permission shows a banner with
  Settings; and the polish (labels, buttons, icons, sizes, the Android navigation bar's indicator) follows the design. Each
  state of the spec has a screenshot on both platforms, the colours the screen uses pass a contrast check, and the owner has
  checked it on a real Android phone and a real iPhone.
- **Out of scope:** the streak pill and its calculation (roadmap step P3); the "no route found" state and directions by
  activity type (P2); the dark map on the gate's Android emulator (the emulator draws it light; the owner's device check
  covers it); any file under `design/` (an agent never edits one); Tracking, History and Details; the shared error texts
  (`RouteUiError` and its messages are unchanged: Route uses texts of its own); the profile button's accessibility label
  "User Profile" (kept, so the tests and VoiceOver keep it); a permanent contrast gate step.
- **Approved by:** the owner, 2026-12-17, by merging the PR that adds this plan (`/docs/epics/` is a protected path).
  O1 to O9 are the owner's decisions of that day; D1 to D7 are approved with the plan.
- **Roadmap step:** P1
- **Design ids:** route
- **Board records:** route-spec-match-check
- **Status:** planned
- **Source:** the owner's task of 2026-12-17 (run the rest of P1 as an epic) and the owner's decisions O1 to O9 below.

## Why an epic

The Route screen is far from its spec on both apps (the comparison of 2026-12-17, "What the code does today"). One shared
contract (the estimated-time rule) comes first; after it, every change splits into an
Android subtask in `androidApp/feature-route` and an iOS subtask in `iosApp/Packages/Route`, whose paths are disjoint, so
each pair runs in parallel. `main` should not hold a Route screen that follows the new design on one app and the old one on
the other, nor half of the panel's states.

## Decisions

The owner's decisions of 2026-12-17:

- **O1** Adding a waypoint: by a tap on the map, as the spec says (both apps use a long press today).
- **O2** Reset keeps the chosen activity type and clears the points and the route.
- **O3** The disabled Generate route on the dark map: rechecked after the panel subtasks (A1, I1), when the button sits on
  the panel's `surface-container`; if it is still hard to see, the run stops and reports it, and the designer adds disabled
  tokens (a design delivery, outside this epic).
- **O4** Location permission off: the spec's banner with Settings, and the disclosure before the first system request
  stays.
- **O5** (changed on 2026-12-17, after the plan's question Q1) The chosen activity type stays stored with the route draft
  and is restored after a relaunch, as today. The draft is stored only once a type is chosen: a draft with points and no
  type is not stored, so a few points placed before the first choice are lost if the process dies in between (accepted).
  No schema change, no Room migration; the existing restore tests stay as they are.
- **O6** P1 ends without the streak pill (P3) and without "no route found" (P2). The Android navigation bar's indicator is
  part of P1, one small Android subtask at the end.
- **O7** New permanent gate steps: none. The contrast check is a one-off measurement in the closing subtask.
- **O8** After wave 9 (all behaviour built, before the polish), the run stops: the screenshots of the main states on both
  platforms go onto the integration branch, and the run waits for the owner's chat Claude to say go ("A review stop after
  wave 9").
- **O9** The epic PR does not delete `route-spec-match-check`: a small PR after the full UI run of `main` on the merge
  commit and the owner's device check ticks P1 and deletes the record ("After the epic").

Decisions of this plan, approved with it:

- **D1** The estimated-time rule lives in `domain` (`tm-android`, "Compose": logic both apps need belongs there): minutes =
  distance ÷ the type's default speed (walking 5, running 10, cycling 18 km/h), rounded to the nearest minute, at least 1.
  Each app formats it with its own strings (the owner's answer to Q2): under an hour "≈ 25 min"; from an hour "≈ 1 h 10 min";
  a whole number of hours "≈ 2 h".
- **D2** Route uses texts of its own for its banner ("No connection. Your points are kept.", "Location permission is
  off.") instead of changing the shared `RouteUiError` messages, which other screens show.
- **D3** The Route line (width 6) and the dashed preview are composables of `feature-route`, not of `core-ui`: the
  `core-ui` line is also Tracking's and Details', which keep their width. The only `core-ui` change is a tap callback on
  `TrailGoogleMap` (A4).
- **D4** Start without a route uses the existing hand-over to Tracking with an empty list of planned points
  (`AppRoute.Tracking(startPoint, plannedRoutePoints, selectedActivityType)` already takes one): no navigation change.
- **D5** The screenshots of every state are taken by screenshot-only test classes, run on demand and kept out of the gate's
  suites (as `LaunchPerformanceTests` is on iOS); the screenshots are committed on the integration branch, embedded in the
  epic PR by that commit's SHA, and removed in the next commit, so `main` gets none (as for #654 and #655).
- **D6** The text "Start" exists on the iOS Tracking screen too, so the new Route buttons get accessibility identifiers, and
  the UI tests find them by identifier, not by label.
- **D7** The screenshot commits and their removal (D5, and the review stop after wave 9) are the orchestrator's own commits
  on the integration branch, outside every subtask's `allowed_paths`; the start check and the subtask path checks do not
  apply to them.
- **D8** (the designer's decision, given by the owner on 2026-12-17 during the run) With 1 or 2 points and no type, the
  screen shows the content of `route.placing` as the spec defines it (the counter "n of 3 points", the hint "Tap a point to
  remove it", the progress bar, Reset): `route.placing` does not depend on the type. The hint "Choose an activity type
  first." appears only at 3 points (`route.ready-no-type`); Generate stays disabled until a type is chosen. Until A3 and I3
  build that content, A1 and I1 show no hint at 1 or 2 points.
- **D9** (the owner, 2026-12-17, during the run) A session stored without a type, offered again by
  `SavedSessionOfferViewModel`, starts with Running, today's value, as the offer's own fallback: the Route screen has no
  default type any more (A1).
- **D10** (the designer's decision, given by the owner on 2026-12-17 during the run) Generate route is not shown before the
  third point, not even disabled, in the empty and the placing states, as the spec says: Android in A3, iOS in I5.
- **D11** (the designer's decision, 2026-12-17) route.empty-no-type shows the spec's disabled Start on Android too (A3), as
  iOS does since I3.
- **D12** (the designer's decision, 2026-12-17) The iOS panel does not cover the Google logo: I5 owns it; the screenshots
  show it.
- **D13** (the owner, 2026-12-17, a standing permission for every subtask of this epic) A test file that is not a protected
  path, under androidApp/** or iosApp/**, outside the subtask's allowed paths, may be changed in that subtask when its only
  change is what the subtask's own change made stale (a locator, an assertion, a class name), with no new behaviour in it; the
  PR description lists each such file. Anything else outside the paths (a protected path, a file that is not a test,
  config/) still stops the run.
- **D14** (the owner, 2026-12-17) `IOS_UI_LIMIT` is 1500 s (I4, config/ui-test-limits.properties); the iOS trigger is 80 % of it,
  1200 s, measured from each gate's log. Measured: the gates of I1 and I4, 40 and 43 UI tests, 771.5 s and 823.7 s of tests,
  890 s and 977 s for the step.
- **D15** (the designer's decision, given by the owner on 2026-12-18 at the review stop) The Route screen shows the distance
  with one decimal ("4.2 km"), as the spec says; the Tracking screen keeps its format. A9 and I9 own it, as they change the
  texts.
- **D16** (the designer's decision, given by the owner on 2026-12-18 at the review stop) The iOS panel does not cover the
  Google logo (the spec: the bottom stack has the logo left and the zoom buttons right above the panel, and the panel never
  covers them). D12 asked it of I5; the review-stop screenshots show the logo's "G" still behind the panel in every state.
  I9 fixes it, with a check in its UI tests that fails when the panel covers the logo.
- **D17** (the designer's decision, 2026-12-18) The Reset button reads "Reset" on both platforms, never "Reset route" (which
  wraps to two lines on Android); the button that creates the route reads "Generate route" (not "Generate Route"); in the
  routed state the button reads "Start" with the play icon, as the spec says (today "Start Tracking" with no icon). A9 and I9.
- **D18** (the designer's decision, 2026-12-18) S2's screenshots of the routed state show the solid route line along the
  three pins: the fake directions answer of the screenshot classes is test-only data that follows the pins (today a small
  unrelated square on iOS, nothing visible on Android), and the screenshot class fails when the solid line is not in the
  routed picture. S2 also takes the Android permission banner, takes iOS route.empty-type after the selection animation has
  ended, and keeps the UI-test probe overlay (Refresh, Release, Add waypoint) out of every screenshot.
- **D19** (the designer's decision, 2026-12-18) The Settings button stays directly under the permission banner, as A8 and I8
  built it.
- **D20** (the owner, 2026-12-18, the stop before S2) S2's paths gain `iosApp/TrailMetrics/UITestSupport/UITestProbeView.swift`
  and, if the switch needs it, the one line of `iosApp/TrailMetrics/TrailMetricsApp.swift` that shows the probe: the probe gets
  a hide switch that only S2's screenshot classes use; every other UI test keeps the overlay as today.
- **D21** (the designer's decision, given by the owner on 2026-12-18) The large-text rule wins over the panel error banner's
  two-line limit: no banner text is cut with an ellipsis, on either platform. Built as the fix F2 inside paths the plan
  already gave the Route subtasks (`androidApp/feature-route/**`, `iosApp/Packages/Route/**`), before S2. The designer also
  kept, as built: no "Profile" heading above the iOS Weight row (I11), the Android navigation bar's selected label in
  on-surface (A13), and one decimal at every length ("0.8 km", D15).
- **D22** (the owner's decision, the designer's design, 2026-12-18, the stop after S2) The spec's large-text rule applies to
  both platforms. S2's screenshots showed iOS at the largest Dynamic Type size cutting the type labels, crushing Reset and the
  panel taking more than half the screen without scrolling; no subtask had it. The subtask I12 builds it on iOS, as A12 did on
  Android, and S2's iOS large-text screenshots are taken again.
- **D23** (the owner's decision, 2026-12-18) The iOS "Profile and settings" sheet's grouped Weight row shows only the value
  ("70.0") with no label. The row carries the label "Weight (kg)" on the left and the value on the right, as a grouped iOS row,
  with the helper "Used to estimate calories." below it, as the Android sheet reads. In I12; S2's iOS profile-settings
  screenshots are taken again. The designer also kept, as built: Android at 2x in route.routed (the panel scrolls, no scroll
  hint); the Android dark map and the miles in the screenshots are effects of the emulator (the owner's device check covers
  them); the three contrast rows under their minimum (the progress bar's off segment, the waypoint pin on the dark map, the
  pin's white outline on the light map) are accepted, with their reasons in the epic PR.

## Design

| Subtasks | Design |
|---|---|
| S1 | no design (no UI) |
| A1, I1 | `design/route/spec.md#route.empty-no-type`, `#route.ready-no-type`; "Layout (both platforms)", the panel and the type selector |
| A2, I2 | `#route.empty-type` |
| A3, I3 | `#route.placing`, `#route.ready` |
| A4, I4 | `#route.placing` and `#route.routed` (map overlays); "Owner decisions", waypoints and preview |
| A5, I5 | `#route.generating`; "Edge cases", a type change while a route exists |
| A6, I6 | `#route.routed` |
| A7, I7 | `#route.error-offline` |
| A8, I8 | `#route.error-offline` (the permission banner); "Edge cases", location permission off |
| A9, I9 | "Layout (both platforms)", buttons and the type selector; the labels of every state |
| A10, I10 | "Platform notes", icons |
| A11 | "Layout (both platforms)", the profile button; `#route.profile-settings`, the weight field |
| I11 | `#route.profile-settings` (title and helper text on iOS) |
| A12 | "Edge cases", large text |
| A13 | "Platform notes", the navigation bar |
| S2 | every state of the spec (screenshots), `design/tokens.json` (contrast) |

## What the code does today (read on 2026-12-17)

Read by comparing the spec's states, layout, owner decisions and edge cases with the Route code of both apps. On both: a
type is preselected (Running; iOS sets Running again on Reset); the selector, the panel and Start appear only after a route
exists; Generate sits on the map outside any panel; there are no hints, counters, progress bar, dashed preview, distance or
time; waypoints are added by a long press; pins are not numbered; a Reset icon sits at the top right; the generating state
is a spinner in the button; a type change only stores the type; errors are a snackbar (Android) or alerts (iOS) with
"Retry" and the text "No internet connection. Check your connection and try again."; a missing permission re-asks the
system (Android) or shows "Location permission is required to plan a route." (iOS). The route line is 12 wide on Android and
4 on iOS. Android: the panel is a Card in `surfaceContainerHigh` with 12 dp corners and 4 dp elevation; the selector is
Material's outlined row with the icon beside the label; the profile button is 40 dp; the weight field has 4 dp corners;
at 2x text the labels break mid-word; the navigation bar's indicator is `primary` at 12 %. iOS: the panel has 16 pt corners
and no shadow; the profile sheet's title is "User Profile" and it has no helper text; the icons are `person.fill` and
`arrow.clockwise`, and Start has no `play.fill`. The colour pairs the screen uses all pass WCAG AA in both themes (lowest:
`on-error-container` on `error-container`, dark, 5.51:1).

## Subtasks

```yaml
- id: S1
  title: Add the estimated-time rule
  branch: feature/route-redesign-shared
  skills: [tm-kmp-shared, tm-testing, tm-robustness]
  depends_on: []
  gate_with: []
  duties: []
  allowed_paths:
    - domain/src/commonMain/kotlin/dev/roozbahani/trailmetrics/domain/route/EstimatedTime.kt
    - domain/src/commonTest/kotlin/dev/roozbahani/trailmetrics/domain/route/EstimatedTimeTest.kt
    - config/swift-api/**
  design: no design (no UI)
  ui_risk: none
  acceptance:
    - estimatedMinutes(distanceMeters, activityType) returns distance ÷ (5, 10 or 18 km/h) in minutes, rounded to the nearest
      minute, at least 1; kotlin.test cases for each type, 0 m, a rounding edge and a route over an hour.
    - The Swift view of estimatedMinutes is named in the subtask's "Named by the plan" (the shared contract both apps read).
  tier2: EstimatedTimeTest. Nothing user-visible yet.

- id: A1
  title: Android Route shows the panel with the activity type always, and no type until the user picks one
  branch: feature/route-redesign-android-panel
  skills: [tm-android, tm-robustness, tm-testing, design-folder]
  depends_on: [S1]
  gate_with: []
  duties:
    - Reset keeps the chosen type and clears the points and the route (O2).
    - The draft is stored only once a type is chosen; a stored draft restores its type as today (O5).
  allowed_paths:
    - androidApp/feature-route/**
    - androidApp/app/src/androidTest/**
    - androidApp/app/src/main/kotlin/dev/roozbahani/trailmetrics/SavedSessionOfferViewModel.kt
    - androidApp/app/src/test/kotlin/dev/roozbahani/trailmetrics/SavedSessionOfferViewModelTest.kt
  design: design/route/spec.md#route.empty-no-type, design/route/spec.md#route.ready-no-type
  ui_risk: every later Android subtask builds on this panel
  acceptance:
    - The panel (surface-container, radius-xl, 16 padding, elevation-2) holds "Activity type", the selector and the state
      content in every state; Generate sits in it.
    - No type is selected at a fresh start; after Reset the chosen type stays; a relaunch restores the stored draft with its
      type; points placed before any type is chosen are not stored.
    - With no type, Generate is disabled and the hint reads "Choose an activity type to start." (no points) or "Choose an
      activity type first." (3 points).
    - O3 rechecked: the disabled Generate on the dark theme, on the panel, is reported in the hand-back with a screenshot.
  tier2: RouteScreenTest and RouteViewModelTest cases for each statement (named in the subtask's hand-back); the tests listed
    under "Existing tests" for A1 changed as named there.

- id: I1
  title: iOS Route shows the panel with the activity type always, and no type until the user picks one
  branch: feature/route-redesign-ios-panel
  skills: [tm-ios, tm-robustness, tm-testing, design-folder]
  depends_on: [S1]
  gate_with: []
  duties:
    - Reset keeps the chosen type and clears the points and the route (O2).
    - The draft is stored only once a type is chosen; a stored draft restores its type as today (O5).
  allowed_paths:
    - iosApp/Packages/Route/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: design/route/spec.md#route.empty-no-type, design/route/spec.md#route.ready-no-type
  ui_risk: every later iOS subtask builds on this panel
  acceptance:
    - The same four statements as A1, on iOS (50 pt buttons, the panel in surface-container, radius-xl, 16 padding, elevation-2).
  tier2: RouteViewModelTests and RouteViewModelDraftTests cases for each statement; the XCUITests listed for I1 changed as
    named there.

- id: A2
  title: Android Route starts tracking without a route while no point exists
  branch: feature/route-redesign-android-start-no-route
  skills: [tm-android, tm-robustness, tm-testing, design-folder]
  depends_on: [A1]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-route/**
    - androidApp/app/src/androidTest/**
  design: design/route/spec.md#route.empty-type
  ui_risk: none
  acceptance:
    - With a type and no point, the panel shows "Tap the map to plan a route, or start right away." and an enabled Start
      with a play icon that starts tracking from the current location with no planned points; with the first point Start
      disappears.
  tier2: RouteViewModelTest and RouteScreenTest cases (start with no points: the hand-over carries an empty plan).

- id: I2
  title: iOS Route starts tracking without a route while no point exists
  branch: feature/route-redesign-ios-start-no-route
  skills: [tm-ios, tm-robustness, tm-testing, design-folder]
  depends_on: [I1]
  gate_with: []
  duties: []
  allowed_paths:
    - iosApp/Packages/Route/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: design/route/spec.md#route.empty-type
  ui_risk: none
  acceptance:
    - The A2 statement on iOS.
  tier2: RouteViewModelStartTrackingTests cases; one XCUITest that starts without a route (provisional name
    RouteStartWithoutRouteUITests).

- id: A3
  title: Android Route shows the placing and ready content, with Reset in the panel
  branch: feature/route-redesign-android-placing
  skills: [tm-android, tm-testing, design-folder]
  depends_on: [A2]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-route/**
    - androidApp/app/src/androidTest/**
    - androidApp/app/src/test/kotlin/dev/roozbahani/trailmetrics/MainActivityThemeTest.kt
    - androidApp/benchmark/src/main/kotlin/dev/roozbahani/trailmetrics/benchmark/MinifiedAppSmokeTest.kt
  design: design/route/spec.md#route.placing, design/route/spec.md#route.ready
  ui_risk: none
  acceptance:
    - 1 or 2 points: the counter "<n> of 3 points", the hint "Tap a point to remove it", a 3-segment progress bar and Reset;
      3 points: "3 points placed", Reset and Generate route.
    - No Reset at the top right; Reset in the panel is tonal (secondary-container).
    - Generate route is not shown before the third point, not even disabled, in the empty and the placing states (D10).
    - route.empty-no-type shows the spec's disabled Start (D11).
  tier2: RouteScreenTest cases per state; WaypointMarkerContentDescriptionTest changed as named.

- id: I3
  title: iOS Route shows the placing and ready content, with Reset in the panel
  branch: feature/route-redesign-ios-placing
  skills: [tm-ios, tm-testing, design-folder]
  depends_on: [I2]
  gate_with: []
  duties: []
  allowed_paths:
    - iosApp/Packages/Route/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: design/route/spec.md#route.placing, design/route/spec.md#route.ready
  ui_risk: none
  acceptance:
    - The A3 statements on iOS.
  tier2: RouteViewModelTests cases; AccessibilityAuditUITests and RouteGenerateThenResetUITests changed as named.

- id: A4
  title: Android Route adds a waypoint by a tap, draws the dashed preview, numbered pins and a route line of width 6
  branch: feature/route-redesign-android-map
  skills: [tm-android, tm-robustness, tm-testing, design-folder]
  depends_on: [A3]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-route/**
    - androidApp/core-ui/src/main/kotlin/dev/roozbahani/trailmetrics/core/map/TrailMap.kt
    - androidApp/core-ui/src/test/kotlin/dev/roozbahani/trailmetrics/core/map/**
    - androidApp/app/src/androidTest/**
    - androidApp/benchmark/**
  design: design/route/spec.md#route.placing, design/route/spec.md#route.routed
  ui_risk: every Android UI test that adds a waypoint changes from a long press to a tap
  acceptance:
    - A tap on the map adds a waypoint (O1); a tap on a pin removes it; a long press adds nothing.
    - The dashed preview (on-surface-variant, 3 wide, 7 on 7 off) joins the start pin and the points, closing at 3 points,
      and is replaced by the solid route (primary, 6 wide).
    - Pins are numbered, in `waypoint` with a white outline, hit area at least 44 dp; Tracking's and Details' lines keep
      their width.
  tier2: RouteMapThemeTest changed as named; a RouteMapPreviewTest (provisional) over FakeGoogleMap for the preview and the
    line; RouteScreenTest for tap and remove.

- id: I4
  title: iOS Route adds a waypoint by a tap, draws the dashed preview, numbered pins and a route line of width 6
  branch: feature/route-redesign-ios-map
  skills: [tm-ios, tm-robustness, tm-testing, design-folder]
  depends_on: [I3]
  gate_with: []
  duties: []
  allowed_paths:
    - iosApp/Packages/Route/**
    - iosApp/TrailMetricsUITests/**
    - iosApp/TrailMetrics/UITestSupport/**
    - shared-uitest/src/**
    - config/ui-test-limits.properties
    - config/workflow/scope.json
    - scripts/classify-changes-fixtures/ui-select-files-mode/expect
    - scripts/classify-changes-fixtures/ui-select-new-tracking-class-ignored-for-route/expect
    - scripts/classify-changes-fixtures/ui-select-route-selects-route-classes/expect
    - scripts/classify-changes-fixtures/ui-select-two-packages-union/expect
  design: design/route/spec.md#route.placing, design/route/spec.md#route.routed
  ui_risk: every iOS UI test that adds a waypoint changes from a long press to a tap (the seam UITestWaypointSeam included)
  acceptance:
    - The A4 statements on iOS (hit area at least 44 pt).
  tier2: RouteMapPlanTests and RouteMapColorsTests changed as named; RouteMapLongPressUITests replaced by a tap test
    (provisional RouteMapTapUITests).

- id: A5
  title: Android Route shows the generating state, and a type change clears or regenerates the route
  branch: feature/route-redesign-android-generating
  skills: [tm-android, tm-robustness, tm-testing, design-folder]
  depends_on: [A4]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-route/**
    - androidApp/app/src/androidTest/**
  design: design/route/spec.md#route.generating
  ui_risk: none
  acceptance:
    - While the request runs: a spinner and "Generating your <type> route…", the selector dimmed to 50 % and locked, Reset
      hidden, the dashed line kept.
    - A type change with a route clears it and shows the dashed line; with a generated route it regenerates at once.
    - The robot's assertPanelNotShown, weakened in A3 to check only that Start Tracking is absent, asserts again for the
      generating state what the spec says: Reset is hidden (the owner's condition of 2026-12-17).
  tier2: RouteViewModelTest and RouteScreenTest cases with the held directions call.

- id: I5
  title: iOS Route shows the generating state, and a type change clears or regenerates the route
  branch: feature/route-redesign-ios-generating
  skills: [tm-ios, tm-robustness, tm-testing, design-folder]
  depends_on: [I4]
  gate_with: []
  duties: []
  allowed_paths:
    - iosApp/Packages/Route/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: design/route/spec.md#route.generating
  ui_risk: none
  acceptance:
    - The A5 statements on iOS.
    - Generate route is not shown before the third point, not even disabled, in the empty and the placing states (D10).
    - The panel does not cover the Google logo (D12); the screenshots show it.
  tier2: RouteViewModelGenerationTests cases; RouteGenerateThenResetUITests changed as named.

- id: A6
  title: Android Route shows the route's distance and estimated time
  branch: feature/route-redesign-android-routed
  skills: [tm-android, tm-testing, design-folder]
  depends_on: [A5]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-route/**
  design: design/route/spec.md#route.routed
  ui_risk: none
  acceptance:
    - With a route: the distance (MetricTexts, the locale's unit) with the label "Distance", and "≈ <time>" with the label
      "Estimated time · <type>" from S1's rule, then Reset and Start.
  tier2: RouteScreenTest cases for a short and a long route in each type.

- id: I6
  title: iOS Route shows the route's distance and estimated time
  branch: feature/route-redesign-ios-routed
  skills: [tm-ios, tm-testing, design-folder]
  depends_on: [I5]
  gate_with: []
  duties: []
  allowed_paths:
    - iosApp/Packages/Route/**
  design: design/route/spec.md#route.routed
  ui_risk: none
  acceptance:
    - The A6 statement on iOS.
  tier2: RouteViewModelTests cases (the shown texts).

- id: A7
  title: Android Route shows errors in a banner in the panel, with Try again
  branch: feature/route-redesign-android-error-banner
  skills: [tm-android, tm-robustness, tm-testing, design-folder]
  depends_on: [A6]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-route/**
    - androidApp/app/src/androidTest/**
  design: design/route/spec.md#route.error-offline
  ui_risk: none
  acceptance:
    - A failed request keeps the points and the dashed line and shows a banner in error-container, two lines at most ("No
      connection. Your points are kept." for no connection), with Reset and a primary Try again; no snackbar for it.
    - The robot's assertPanelNotShown, weakened in A3, asserts again for the error state what the spec says (the banner with
      Reset and Try again) (the owner's condition of 2026-12-17).
  tier2: RouteScreenTest cases (no connection, another failure, Try again succeeds); the snackbar tests changed as named.

- id: I7
  title: iOS Route shows errors in a banner in the panel, with Try again
  branch: feature/route-redesign-ios-error-banner
  skills: [tm-ios, tm-robustness, tm-testing, design-folder]
  depends_on: [I6]
  gate_with: []
  duties: []
  allowed_paths:
    - iosApp/Packages/Route/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: design/route/spec.md#route.error-offline
  ui_risk: none
  acceptance:
    - The A7 statement on iOS; no alert for it.
  tier2: RouteViewModelTests error cases; RouteNoConnectionRetryUITests changed to the banner.

- id: A8
  title: Android Route shows "Location permission is off." with Settings, after the disclosure
  branch: feature/route-redesign-android-permission
  skills: [tm-android, tm-robustness, tm-testing, design-folder]
  depends_on: [A7]
  gate_with: []
  duties:
    - The disclosure before the first system request stays (O4).
  allowed_paths:
    - androidApp/feature-route/**
    - androidApp/core-ui/src/main/kotlin/dev/roozbahani/trailmetrics/core/ui/permission/**
    - androidApp/core-ui/src/test/kotlin/dev/roozbahani/trailmetrics/core/ui/permission/**
    - androidApp/app/src/androidTest/**
  design: design/route/spec.md#route.error-offline
  ui_risk: it changes the location permission flow, a surface the system shows
  acceptance:
    - With the permission off: no start pin, Start without a route disabled with an explanation, and the banner "Location
      permission is off." with a Settings button that opens the app's settings; the disclosure still comes before the first
      system request.
  tier2: LocationPermissionRequestTest and RouteScreenTest cases; human check: the system settings page opens (no JVM test
    can open it).

- id: I8
  title: iOS Route shows "Location permission is off." with Settings, after the disclosure
  branch: feature/route-redesign-ios-permission
  skills: [tm-ios, tm-robustness, tm-testing, design-folder]
  depends_on: [I7]
  gate_with: []
  duties:
    - The disclosure before the first system request stays (O4).
  allowed_paths:
    - iosApp/Packages/Route/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: design/route/spec.md#route.error-offline
  ui_risk: it changes the location permission flow, a surface the system shows
  acceptance:
    - The A8 statement on iOS (Settings opens the app's page in Settings).
  tier2: RouteViewModelDisclosureTests changed as named; LocationDisclosureUITests changed as named.

- id: A9
  title: Android Route's buttons, labels and type selector follow the design
  branch: feature/route-redesign-android-buttons
  skills: [tm-android, tm-testing, design-folder]
  depends_on: [A8]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-route/**
    - androidApp/app/src/androidTest/**
    - androidApp/benchmark/**
  design: design/route/spec.md (Layout, buttons and the type selector; the labels of every state)
  ui_risk: the labels every Android UI test looks for change
  acceptance:
    - Buttons are radius-full and 48 dp tall; the labels are "Generate route", "Start", "Reset" and "Try again"; the type
      selector is a tonal track in surface-variant with the icon above the label, the selected segment filled primary.
    - D15: the routed panel shows the distance with one decimal in the locale's unit ("4.2 km", "0.8 mi"), as the spec says,
      formatted in feature-route; core-ui's MetricTexts and the Tracking screen keep their format.
    - D17: Reset reads "Reset" (never "Reset route"), the create button "Generate route", and the routed state's button
      "Start" with the play icon.
  tier2: RouteScreenTest (the routed distance cases to one decimal); ProcessDeathPlanPhase1Test, ProcessDeathPlanPhase2Test
    and MinifiedAppSmokeTest changed as named.

- id: I9
  title: iOS Route's buttons, labels and type selector follow the design
  branch: feature/route-redesign-ios-buttons
  skills: [tm-ios, tm-testing, design-folder]
  depends_on: [I8]
  gate_with: []
  duties: []
  allowed_paths:
    - iosApp/Packages/Route/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: design/route/spec.md (Layout, buttons and the type selector; the labels of every state)
  ui_risk: the labels every iOS UI test looks for change (the Tracking UI tests start from Route)
  acceptance:
    - Buttons are capsules 50 pt tall; the same four labels; the selector track's corners are full; the Route buttons have
      accessibility identifiers and the UI tests use them (D6).
    - D15: the routed panel shows the distance with one decimal in the locale's unit ("4.2 km", "2.6 mi"), as the spec says,
      formatted in the Route package; DesignSystem's MetricsFormat and the Tracking screen keep their format.
    - D17: Reset reads "Reset" (never "Reset route"), the create button "Generate route", and the routed state's button
      "Start" with the play icon.
    - D16: the panel does not cover the Google logo in any state; a UI test fails when it does.
  tier2: LocalizationTests; RouteViewModelRouteSummaryTests (the distance to one decimal); the XCUITests listed for I9
    changed as named.

- id: A10
  title: Android Route's icons are Material Symbols rounded
  branch: feature/route-redesign-android-icons
  skills: [tm-android, design-folder]
  depends_on: [A9]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-route/**
  design: design/route/spec.md, "Platform notes"
  ui_risk: none
  acceptance:
    - Every icon of the Route screen and the profile sheet is a rounded Material symbol, 24 dp.
  tier2: none — icons only; the screenshots of S2 show them.

- id: I10
  title: iOS Route's icons are the spec's SF Symbols
  branch: feature/route-redesign-ios-icons
  skills: [tm-ios, design-folder]
  depends_on: [I9]
  gate_with: []
  duties: []
  allowed_paths:
    - iosApp/Packages/Route/**
  design: design/route/spec.md, "Platform notes"
  ui_risk: none
  acceptance:
    - The profile button uses `person`, Reset `arrow.counterclockwise`, Start `play.fill`; the rest as the spec lists.
  tier2: none — icons only; the screenshots of S2 show them.

- id: A11
  title: Android's profile button is 48 dp and the weight field has the design's corners
  branch: feature/route-redesign-android-sizes
  skills: [tm-android, tm-testing, design-folder]
  depends_on: [A10]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-route/**
  design: design/route/spec.md (Layout, the profile button), design/route/spec.md#route.profile-settings
  ui_risk: none
  acceptance:
    - The profile button is 48 dp; the weight field's corners are radius-sm (8 dp).
  tier2: RouteScreenTest (the button's size); the field's corners: the screenshots of S2.

- id: I11
  title: iOS profile sheet is titled "Profile and settings" and explains the weight
  branch: feature/route-redesign-ios-profile-sheet
  skills: [tm-ios, tm-testing, design-folder]
  depends_on: [I10]
  gate_with: []
  duties: []
  allowed_paths:
    - iosApp/Packages/Route/**
    - iosApp/TrailMetricsUITests/**
  design: design/route/spec.md#route.profile-settings
  ui_risk: none
  acceptance:
    - The sheet's title is "Profile and settings" and the weight row has the helper "Used to estimate calories."; the
      profile button's accessibility label stays "User Profile".
  tier2: PrivacyPolicyLinkUITests and ThemeChoiceUITests' openProfileSheet changed as named.

- id: A12
  title: Android Route's panel text wraps at large text sizes
  branch: feature/route-redesign-android-large-text
  skills: [tm-android, tm-testing, design-folder]
  depends_on: [A11]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-route/**
  design: design/route/spec.md, "Edge cases", large text
  ui_risk: none
  acceptance:
    - At 2x text no label of the panel breaks inside a word; buttons grow in height; the panel scrolls past half the screen.
  tier2: RouteBottomStackTest's large-text case extended (no label wider than its segment at 2x).

- id: A13
  title: Android's navigation bar uses the secondary-container indicator
  branch: feature/route-redesign-android-nav-indicator
  skills: [tm-android, design-folder]
  depends_on: [A12]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/app/src/main/kotlin/dev/roozbahani/trailmetrics/navigation/TrailMetricsBottomBar.kt
    - androidApp/app/src/test/**
  design: design/route/spec.md, "Platform notes"
  ui_risk: it changes the app's navigation bar
  acceptance:
    - The selected tab's indicator is secondary-container in both themes.
  tier2: a bottom-bar test of the indicator colour (provisional name TrailMetricsBottomBarTest).

- id: S2
  title: Check the Route screen against its spec on both apps (route-spec-match-check)
  branch: chore/route-redesign-spec-match-check
  skills: [tm-testing, design-folder]
  depends_on: [A13, I11]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/app/src/androidTest/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
    - iosApp/TrailMetrics/UITestSupport/UITestProbeView.swift
    - iosApp/TrailMetrics/TrailMetricsApp.swift
  design: every state of design/route/spec.md
  ui_risk: it adds screenshot-only UI test classes (kept out of the gate's suites)
  acceptance:
    - A screenshot-only class on each platform reaches every state of the spec (route.empty-no-type to route.profile-settings)
      in light and dark, and the large-text edge case; the screenshots are committed and removed again on the integration
      branch (D5).
    - D18: the routed screenshots show the solid route line along the three pins, from test-only directions data that
      follows the pins, and the class fails when the line is not in the picture; the Android permission banner is taken;
      iOS route.empty-type is taken after the selection animation has ended; no screenshot shows the UI-test probe overlay.
    - The contrast of every text and icon token pair the Route screen uses is measured from design/tokens.json in both
      themes, at least 4.5:1 for text and 3:1 for icons and other UI; the one-off script and its output are in the epic PR,
      not in the repository (O7).
  tier2: the screenshots and the contrast table in the epic PR; both UI suites in the epic's final gate.

- id: I12
  title: iOS Route's panel follows the large-text rule, and the profile sheet's Weight row is labelled
  branch: feature/route-redesign-ios-large-text
  skills: [tm-ios, tm-testing, design-folder]
  depends_on: [S2]
  gate_with: []
  duties: []
  allowed_paths:
    - iosApp/Packages/Route/**
    - iosApp/TrailMetricsUITests/**
  design: design/route/spec.md, "Edge cases", large text; design/route/spec.md#route.profile-settings
  ui_risk: it changes the panel's layout at large text and the profile sheet, which UI tests open
  acceptance:
    - D22: at iOS's largest Dynamic Type size no panel label is cut off or split inside a word; the buttons stack when they
      do not fit side by side, as on Android; the panel scrolls past half the screen and leaves the Google logo and the zoom
      buttons clear; a UI test covers it. S2's iOS large-text screenshots (ready, routed, error banner) are taken again.
    - D23: the profile sheet's Weight row carries the label "Weight (kg)" on the left and the value on the right, with the
      helper "Used to estimate calories." below it; S2's iOS profile-settings screenshots (light, dark) are taken again.
    - The iOS UI step of the gate stays under the trigger (1200 s, D14).
  tier2: the new UI test of large text; the profile sheet's UI tests; the screenshots in the epic PR.

```

## Waves

- Wave 1: S1
- Wave 2: A1 ∥ I1
- Wave 3: A2 ∥ I2
- Wave 4: A3 ∥ I3
- Wave 5: A4 ∥ I4
- Wave 6: A5 ∥ I5
- Wave 7: A6 ∥ I6
- Wave 8: A7 ∥ I7
- Wave 9: A8 ∥ I8
- Review stop (O8): see "A review stop after wave 9".
- Wave 10: A9 ∥ I9
- Wave 11: A10 ∥ I10
- Wave 12: A11 ∥ I11
- Wave 13: A12
- Wave 14: A13
- Wave 15: S2
- Wave 16: I12 (D22, D23, added after S2)

Disjoint: every Android subtask writes under `androidApp/` only, every iOS subtask under `iosApp/` and `shared-uitest/` only;
no wave holds two subtasks of one platform. The Android hotspots are each one subtask's: `core-ui`'s `TrailMap.kt` (A4) and
`permission/` (A8), `androidApp/app`'s bottom bar (A13); `androidApp/app/src/androidTest/**` is test code, written by one
Android subtask per wave. On iOS, `iosApp/TrailMetrics/UITestSupport/**` is I4's only. Behaviour first (waves 2 to 9), polish
last (waves 10 to 14), as the owner ordered.

## A review stop after wave 9

When A8 and I8 are merged into the integration branch, before wave 10, the run stops (O8):

1. The orchestrator takes screenshots of the main states on both platforms, light and dark: `route.empty-no-type`,
   `route.empty-type`, `route.placing`, `route.ready`, `route.generating`, `route.routed`, `route.error-offline` and the
   permission banner, on the gate's simulator and AVD (as in S2, by hand-driven runs or the existing UI-test seams; the
   screenshot classes of S2 do not exist yet).
2. It commits them on the integration branch and removes them in the next commit (as D5), and records the commit's SHA in
   the run record.
3. The integration branch is local until the epic PR (`epic-orchestration`, "Integration branch"). So that the owner's chat
   Claude can read the screenshots with git, the stop pushes the integration branch once, without a PR. The push goes
   through the push hook like any push: a local review and a gate of that HEAD. `ci.yml` has no push trigger for
   `feature/epic/**`, so the push starts no CI run. This is the plan's one exception to "pushed once, when the epic PR is
   opened"; the branch is pushed again when the epic PR is opened. (The owner, 2026-12-18: this push is dropped; the
   screenshots reached the owner as a zip, and every subtask gate covers the rest. No separate review-stop gate.)
4. The run waits until the owner's chat Claude says go, and then goes on with wave 10. What it asks to change before the
   polish is a re-plan trigger when it changes a subtask's paths or acceptance, otherwise a note for the polish subtasks.

## Responsibilities moved

- **Responsibility:** deciding when the route draft is stored (old: every change of the plan, with the preselected type;
  new: only once a type is chosen, A1 and I1; the store itself is unchanged)
- **1. Lifetime.** Process death before a type is chosen -> the points placed so far are lost (O5, accepted) -> an A1 and an
  I1 draft case (no draft stored while no type); Reset -> the stored draft is cleared as today and the type stays on screen
  (O2) -> RouteViewModelTest, RouteViewModelTests; a relaunch with a stored draft -> its type is restored as today ->
  ProcessDeathPlanPhase2Test, RouteViewModelDraftTests (kept).
- **2. Ordering and timing.** The draft saver writes every change; with a type chosen nothing changes; before it, nothing is
  written -> A1 and I1 draft cases.
- **3. External resources.** none: no resource is tied to the type.
- **4. Threads and contexts.** unchanged: the store and its I/O dispatcher are not touched.
- **5. Exit paths.** A fresh start ends with no type; a relaunch with a stored draft ends with its type; Reset keeps the type
  -> the A1 and I1 cases.

## Existing tests and what the epic does to them

Found on 2026-12-17 by what each test asserts (the preselected type, Generate without a type, the selector only after a route,
a long press, the top-right Reset, the labels, the snackbar and the alerts, the permission flow, Start only after a route,
the spinner-only generating state, a type change, the pins and the line), in `androidApp/feature-route`, `androidApp/core-ui`,
`androidApp/app/src/androidTest`, `androidApp/benchmark`, `iosApp/Packages/Route/Tests`, `iosApp/TrailMetricsUITests` and
`shared-uitest`. About 75 tests; each is changed in the subtask named, in the way named, and none is deleted without its
replacement named.

| Subtask | Test (class: method or line) | What it asserts today | What happens |
|---|---|---|---|
| A1 | RouteStateTest: `defaults are empty, not loading and Running` | default type Running | changed: default no type |
| A1 | RouteViewModelTest: `selecting an activity type updates the state`, `reset restores defaults...`, `starting tracking after saving a profile navigates...` | Running default, Reset to Running, a Running payload | changed: no default, Reset keeps the type, the chosen type in the payload |
| A1 | RouteViewModelDraftTest: the cases at its type assertions (restores type; waypoint wins; every change saved incl. type; Reset clears plan) | a stored and restored type; some rely on Running being preselected | kept (O5): the restore assertions stay; a case that stored the preselected Running without choosing a type chooses it first, with the same stored and restored values |
| A1 | RouteViewModelRepeatedStartTrackingTest: `a Start tracking tap after a reset cleared the route during the profile read navigates` | a Running payload | changed: the chosen type |
| A1 | RouteScreenTest: `Start Tracking with a saved profile starts tracking once...`, `tapping Start Tracking twice...`; RouteBottomStackTest: `before a route exists the logo and the zoom buttons sit above the Generate Route button` | Running payload; the panel only after a route | changed: a type chosen first; the panel always |
| A1 | ProcessDeathPlanPhase2Test, ProcessDeathPlan.kt (PLAN with Cycling) | the type Cycling is restored after process death | kept (O5) |
| A1 | RouteScreenTest: every test through the robot's `showRouteGenerating` or `assertPanelShown`/`assertPanelNotShown` (the three `... while Generate is in flight leaves no route on screen ...`, `a map long-press after a route is shown hides the route ...`, `removing a waypoint after a route is shown hides the route`, `the panel's Reset hides the route and the waypoints`, `Generate is enabled only from the third waypoint on`, `while the directions call is in flight ...`, `tapping Generate twice ...`, `a failed directions call ...`, `a directions call with no connection ...`, `Start Tracking passes the activity type selected in the panel`, `Start Tracking without a saved profile ...`, `the profile sheet's Save is disabled ...`, `the profile sheet saves a valid weight once and closes`, `Start Tracking retried while the error ...`, `Start Tracking retried without a profile ...`) | Generate and the panel with the preselected type; the panel only after a route | changed: the helper chooses a type first; `assertPanelShown`/`assertPanelNotShown` mean the routed content, not the type labels (the selector is always shown) |
| A1 | RouteViewModelRepeatedStartTrackingTest: every test through its `generate()` helper (the six cases with `generate()`), and its `NAVIGATE` value | a Running payload with no choice | changed: the helper chooses a type first; `NAVIGATE` carries the chosen type |
| A1 | RouteViewModelUnreadableProfileTest: `Start Tracking with an unreadable profile requests a new one without a second error`, `saving a profile after an unreadable one replaces it and Start Tracking navigates` (its `generateRoute()` helper; the non-null type it passes) | a Running payload with no choice | changed: the helper chooses a type first; the chosen type in the payload |
| A1 | RouteViewModelTest: `starting tracking reads the profile from the repository, not from the state`, `starting tracking after a map tap does not navigate until a new route is generated` (also in A2's row) | navigation with the preselected type | changed: a type chosen first (A2 changes the second again for its own behaviour) |
| A1 | RouteViewModelDraftTest: `Reset clears the stored plan and keeps only the new start point` | Running stored after Reset | changed: the kept type is stored after Reset (O2) |
| A1 | SavedSessionOfferViewModelTest: `a session stored without a type is offered with the route screen's default type` | `RouteState().selectedActivityType` | changed: the offer's own fallback, Running (D9) |
| I1 | RouteViewModelTests: `test_init_loadsCurrentLocationAndUserProfile`, `test_onResetClicked_restoresDefaultsAndReloadsLocationAndProfile`; RouteViewModelStartTrackingTests: `test_onStartTrackingClicked_tappedTwiceWhileProfileReadRuns_navigatesOnce`, `test_onStartTrackingClicked_afterFirstTapFinished_navigatesAgain` | default .running, Reset to .running, a running payload | changed as for A1 |
| I1 | RouteViewModelDraftTests: `test_init_restoresStoredPlanWithMarkersRouteAndActivityType`, `test_failingRead_startsEmptyPlanWithoutErrorAndKeepsStoredRow`, `test_everyChangeOfWaypointsRouteAndActivityType_isSaved`, `test_reset_clearsStoredPlanAndKeepsOnlyTheNewStartPoint`; shared-uitest UiTestScenario PlannedRouteInRoomStore / RoomStoredRoutePlan | a stored and restored type | kept (O5), as for A1's draft tests |
| I1 | RouteViewModelTests: `test_canGenerateRoute_requiresStartPointAndThreeWaypoints`, `test_onStartTrackingClicked_profileLoadFails_emitsGeneralErrorWithoutNavigating`; RouteViewModelStartTrackingTests: `test_onStartTrackingClicked_tappedTwiceWithoutProfile_requestsProfileOnce`, `test_onStartTrackingClicked_tappedTwiceWhileProfileReadFails_showsOneErrorAndLaterTapWorks`; RouteViewModelUnreadableProfileTests: `test_saveUserProfile_afterUnreadableProfile_replacesItAndStartTrackingNavigates` (through `makeViewModelWithGeneratedRoute` in Support/RouteTestSupport.swift and the unreadable-profile helper) | Generate and navigation with the preselected type | changed: the helpers choose a type first; `canGenerateRoute` also needs a type |
| I1 | RouteViewModelDraftTests: `test_mapTappedBeforePlanLoads_winsAndLoadedPlanIsDropped`, `test_failingSave_isLoggedAndPlanningGoesOn` | a tap with no choice stores the draft with .running | changed: a type chosen before the tap (O5: nothing is stored without a type) |
| I1 | XCUITests through `XCUIApplication+RouteMap` (`addRouteWaypoints`, `pressRouteMapWaypoints`), which wait for an enabled Generate: RouteGenerateThenResetUITests, RouteGenerateTwiceUITests, RouteNoConnectionRetryUITests, RoutePlanRelaunchUITests, PrivacyPolicyLinkUITests, LocationDisclosureUITests, RouteMapLongPressUITests, StartWaitsForRestoreUITests, FinishedSessionDiscardUITests, TrackingSessionNotSavedUITests, TrackingSessionNotSavedWithErrorUITests, TrackingFinishTwiceUITests, SessionEndedNotificationUITests, LiveActivityStopUITests, LaunchPerformanceTests+TrackingSession | Generate enabled with the preselected type | changed: the helper chooses a type first (one place in `XCUIApplication+RouteMap`) |
| A2 | RouteViewModelTest: `starting tracking after a map tap does not navigate until a new route is generated`, `starting tracking emits nothing...no route`, `starting tracking emits nothing when a reset clears...`; RouteViewModelRepeatedStartTrackingTest: `a Start tracking tap after one that found no route navigates once a route exists` | no Start without a route | changed: with no point Start navigates with an empty plan; with points and no route it does not |
| A3 | RouteScreenTest: `Reset while Generate is in flight...` (clickResetIcon); WaypointMarkerContentDescriptionTest (finds "Reset route") | the top-right Reset | changed: Reset in the panel; the robot's clickResetIcon goes |
| A3 | RouteScreenTest through the robot's `assertPanelNotShown`: `a waypoint added while Generate is in flight leaves no route on screen once the call returns`, `a waypoint removed while Generate is in flight ...`, `a map long-press after a route is shown hides the route until a new one is generated`, `removing a waypoint after a route is shown hides the route`, `while the directions call is in flight Generate is disabled and shows the loading indicator`, `a failed directions call shows the error and Generate can be tapped again while it is shown`, `a directions call with no connection shows the no-connection message and Retry generates the route` | no "Reset route" while no route is shown | changed: `assertPanelNotShown` checks only that Start Tracking is absent, for now (A5 and A7 restore the spec's assertion for their states) |
| A3 | RouteScreenTest through `assertGenerateDisabled` at 2 points: `with no type there is no hint at one or two points and Generate is disabled with a hint at three`, `Generate is enabled only from the third waypoint on` | a disabled Generate at 2 points | changed: Generate is not shown at 1 or 2 points (D10) |
| A3 | RouteScreenTest: `the panel's Reset keeps the chosen type`, `Generate is enabled only from the third waypoint on`, `the panel's Reset hides the route and the waypoints`, `Reset while Generate is in flight leaves no route on screen once the call returns` | a disabled Generate with a type and no point | changed: Generate is not shown in the empty state (D10) |
| A3 | MainActivityThemeTest: `no frame is drawn and nothing is composed until the stored theme is known` (its `routeButton()`); MinifiedAppSmokeTest (its waits for Route at launch and after History) | "Generate Route" on the first screen | changed: they find the Route screen by the panel's "Activity type" label (D10); nothing else changes |
| I3 | AccessibilityAuditUITests: `test_routeScreen_passesTheAccessibilityAudit` (route.resetButton); RouteGenerateThenResetUITests: `test_resetWhileGenerating_leavesACleanScreen` | the top-right Reset | changed: the panel's Reset |
| A4 | RouteMapThemeTest: `the light theme draws a light map...`, `a theme change while the map is shown recolors it...` (marker pixels); RouteScreenRobot.longPressMap and the tests using it | the LocationOn pin's pixels; a long press adds | changed: the numbered pin's pixels; longPressMap becomes tapMap |
| A4 | MinifiedAppSmokeTest; ProcessDeathPlanPhase1Test | waypoints added by a long press (if they add any) | changed to a tap where they add one |
| I4 | RouteMapLongPressUITests: `test_longPress_addsAWaypoint`; XCUIApplication+RouteMap pressRouteMapWaypoints and addRouteWaypoints, UITestWaypointSeam (didLongPressAt); LaunchPerformanceTests+TrackingSession: `test_trackingSession_staysRecordingForTheDuration`; RouteMapColorsTests (pin icon identity) | a long press adds; the pin icon | changed to a tap; the new pin |
| I4 | config/workflow/scope.json (the Route UI selection) and the classify-changes fixtures ui-select-files-mode, ui-select-new-tracking-class-ignored-for-route, ui-select-route-selects-route-classes, ui-select-two-packages-union (their expect files) | the class Route/RouteMapLongPressUITests | changed: RouteMapLongPressUITests -> RouteMapTapUITests in each; no other class is removed from or added to a selection |
| A5 | RouteScreenTest: `while the directions call is in flight Generate is disabled and shows the loading indicator` | a spinner only, the panel hidden | changed: the spinner and text, the dimmed selector |
| I5 | RouteGenerateThenResetUITests: `test_resetWhileGenerating_leavesACleanScreen` | the generating state | changed: Reset hidden while generating |
| I5 | TrackingStopConfirmsUITests: `test_stopWhileTracking_confirmed_discardsTheSessionAndGoesBackToTheRouteScreen`; SessionEndedNotificationUITests: `test_notificationTapWithTheAppTerminated_landsOnTheRouteScreen_withNoSessionToOffer`; LiveActivityStopUITests: both tests (through `expectRouteScreenWithNoSession`) | `route.generateButton` on an empty Route screen | changed: they find the empty Route screen by another element of it (Generate is not shown before the third point, D10) |
| A7 | RouteScreenTest: `a failed directions call shows the error...`, `a directions call with no connection ... Retry`, `Start Tracking retried while the error of a failed profile read...`, `...retried without a profile while the error is shown`, `two errors in a row are shown one after the other in order`; RouteScreenRobot's snackbar helpers | a snackbar with Retry | the directions errors: changed to the banner with Try again; the profile-read errors keep the snackbar (they are not route states) unless the subtask shows they belong in the banner |
| I7 | RouteNoConnectionRetryUITests: `test_generateWithNoConnection_showsAlertAndRetryShowsRoute` | an alert with Retry | changed: the banner with Try again |
| A8 | RouteScreenTest: `a missing location permission shows the disclosure...`, `granting location after the disclosure loads the current location`; LocationPermissionRequestTest: `refusal with no rationale due shows the settings dialog and Open settings...`, `Not now closes the settings dialog...` | the disclosure, the settings dialog | the disclosure kept (O4); the settings dialog changed to the banner's Settings where the subtask shows they are the same path |
| I8 | RouteViewModelDisclosureTests: `test_onDisclosureDeclined_turnsPlanningOff...`, `test_onTurnOnRoutePlanningClicked_presentsTheDisclosureAgain`, `test_onGenerateRouteClicked_notAccepted_presentsTheDisclosure...`; LocationDisclosureUITests: `test_notNow_leavesPlanningOff_andContinue_turnsItOn` | "Not now" and "Turn on route planning" | the disclosure kept (O4); "Turn on route planning" changed to the banner where it is the same path |
| A9 | ProcessDeathPlanPhase1Test, ProcessDeathPlanPhase2Test, WaypointMarkerContentDescriptionTest, MinifiedAppSmokeTest; RouteScreenRobot's labelOf | "Start Tracking", "Reset route", "Generate Route" | changed to the new labels |
| I9 | LocalizationTests (its "Generate Route" label assertion); RouteGenerateThenResetUITests, RouteGenerateTwiceUITests, RouteNoConnectionRetryUITests, RoutePlanRelaunchUITests, PrivacyPolicyLinkUITests, and the Tracking UI tests that start from Route (FinishedSessionDiscardUITests, LiveActivityStopUITests `test_stopWithTheAppTerminated_...`, SessionEndedNotificationUITests `test_routeEnd_...` and `test_notificationTapWithTheAppTerminated_...`, StartWaitsForRestoreUITests, TrackingFinishTwiceUITests, TrackingSessionNotSavedUITests, TrackingSessionNotSavedWithErrorUITests), LaunchPerformanceTests+TrackingSession | "Start Tracking", "Generate Route" by label | changed: by accessibility identifier (D6) |
| I11 | PrivacyPolicyLinkUITests: `test_privacyPolicyLink_inTheProfileSheet_opensSafari`; ThemeChoiceUITests.openProfileSheet | the navigation bar "User Profile" | changed: "Profile and settings" |
| A12 | RouteBottomStackTest: `with large text the panel stays below half of the screen and covers neither` | the panel at 2x | extended |

Kept (read, not affected): the generation, draft-free events, profile and theme tests of both apps (RouteViewModelFailureTest,
RouteViewModelUnreadableProfileTest, RouteViewModelThemeModeTest, ProfileSheetLayoutTest, ProfileSheetThemeTest,
PrivacyPolicyLinkTest, PlanBoundsTest, RouteModuleTest, RouteViewModelGenerationTests, RouteViewModelThemeTests and the
others listed as kept in the search of 2026-12-17). A red test the table does not name is a stop of its subtask.

## Subtasks with an interim state

None: S1 only adds a rule that nothing reads until A6 and I6.

## UI-risky subtasks

A1, I1 (every later subtask builds on the panel), A4, I4 (every UI test that adds a waypoint changes), A8, I8 (the
permission flow), A9, I9 (the labels the UI tests look for), A13 (the navigation bar), S2 (new UI test classes).

## New permanent gate steps

none: no subtask adds a permanent gate step (O7; the contrast check is a one-off measurement in S2).

## Acceptance coverage

| Goal criterion | Subtask | Check that proves it |
|---|---|---|
| No type until the user picks one; the selector always visible in the panel | A1, I1 | the A1 and I1 test cases |
| Start without a route | A2, I2 | the A2 and I2 cases; RouteStartWithoutRouteUITests (provisional) |
| Placing and ready content, Reset in the panel | A3, I3 | the A3 and I3 cases |
| Tap to add, dashed preview, numbered pins, route line width 6 | A4, I4 | RouteMapPreviewTest (provisional), RouteMapTapUITests (provisional) |
| Generating, a type change | A5, I5 | the A5 and I5 cases |
| Distance and estimated time | S1, A6, I6 | EstimatedTimeTest; the A6 and I6 cases |
| Error banner | A7, I7 | the A7 and I7 cases |
| Permission banner with Settings | A8, I8 | the A8 and I8 cases; a human check (the settings page opens) |
| Polish | A9 to A13, I9 to I11 | the named tests; the screenshots |
| Every state on screen, contrast, both UI suites, a real device | S2, the epic's final gate, the owner | the screenshots and the contrast table in the epic PR; the final gate; the owner's check |

## Re-plan trigger

- O3: the disabled Generate route is still hard to see on the dark panel after A1 or I1: stop, report with screenshots; the
  designer adds disabled tokens.
- A subtask needs a path outside its `allowed_paths` (for example the app's navigation for Start without a route, against
  D4, or `RouteUiError` for the banner, against D2): stop and ask.
- The estimated time needs more than D1's rule (the user's own median speed, which the spec says comes later): stop.
- A state of the spec cannot be built as drawn on one platform: stop, report it for the designer; no invented layout.
- The iOS UI step of a subtask's gate or of the final gate takes more than 80 % of `IOS_UI_LIMIT` (1200 s at 1500, D14),
  measured from each gate's log, or is cut by `IOS_UI_LIMIT`: stop and report
  the measured times of that step and of the tests that were added. The run does not raise the limit
  (`config/ui-test-limits.properties` is protected; the owner decides), does not count the timeout as a fix attempt, and does
  not start the next subtask.

## Epic-level Tier 2

- Every state of the spec on both platforms, light and dark, and the large-text edge case: the screenshots of S2 in the epic
  PR, taken on the gate's simulator (`TrailMetrics_UITest`, iPhone 17, iOS 26.5) and the gate's AVD (`TrailMetrics_UITest`,
  pixel_10, 1080×2424).
- The contrast of the token pairs the screen uses: S2's table in the epic PR.
- Both UI suites: the epic's final gate runs the Android and iOS UI suites on the integrated branch.
- The owner's real-device check (an Android phone and an iPhone, light and dark), before merging the epic PR: no type, then
  choose one, then Start without a route; place 1, 2 and 3 points (the dashed preview, the counter, the progress bar);
  Generate (the generating state), the route with its distance and time; change the type (the route is cleared and
  generated again); airplane mode (the banner and Try again); location permission off (the banner and Settings, which opens
  the settings page); the profile sheet (a theme applies at once; Cancel and Save); the dark map style; the largest text
  size; the Google logo and the zoom buttons never covered.
- The duration of the iOS UI step: the orchestrator reads it from each gate's log (a subtask's and the final gate) and writes
  it in the run record; more than 80 % of `IOS_UI_LIMIT` (1200 s), or a cut by `IOS_UI_LIMIT`, is a stop ("Re-plan trigger").
- After the merge, P1's line "Both UI suites green on the merged commit. Owner checked it on a real device." needs the full
  UI run of `main` on the merge commit, which the epic PR cannot show (see "After the epic").

## After the epic

The epic PR does not delete `route-spec-match-check` (O9). The epic's board commit sets this plan's `Status` to `done` and adds
nothing else. P1's last definition-of-done line needs a fact that exists only after the merge (the full UI run of `main` green
on the merge commit), so a small PR after that run and the owner's device check ticks P1 and deletes the record
(`pr-workflow`, `board.md`, rule 2). P1's definition-of-done lines in `docs/roadmap.md` are not changed by this epic.
