# Route screen: design spec

design_id: route
roadmap_step: P1
board_records: route-android-bottom-stack, route-android-settings-sheet, route-spec-match-check

Source of the visuals: `design/route/index.html` (all states, Android and iOS, light and dark). Colors, type, spacing, radii and shadows: `design/tokens.json`. State ids below are stable: epic plans and reviews refer to `design/route/spec.md#<state-id>`.

## Goal

Route is the main screen. The user picks an activity type, optionally plans a loop route on the map, and starts tracking. Two ways to start: with a route (at least 3 points, generated) or without a route (from the current location). Both open Tracking.

## Owner decisions (interview)

- The activity type is chosen explicitly every time. Nothing is preselected. The selector is always visible, because route and Start depend on it. Start and Generate route stay disabled until a type is chosen, with a hint that says why.
- The route depends on the type: running and walking use foot paths, cycling uses bike routes. Changing the type regenerates the route.
- Waypoints: tap the map to add, tap a point to remove it. No dragging (it conflicts with panning). No undo button. Reset clears all points and the route.
- Start without a route is available while no point exists. With the first point it disappears. At 3 points Generate route is enabled. After the route exists, Start is shown.
- Preview before Generate: a dashed straight line joins the start pin and the points (closing back to the start pin at 3 points). It is replaced by the solid route when the route arrives. Adding or removing a point, or changing the type, clears the route and brings the dashed line back. No distance or time is shown on the preview.
- Estimated time = distance / speed. Defaults 5 km/h walking, 10 km/h running, 18 km/h cycling; later the user's own median.
- Weight is used if saved, otherwise asked after Start.
- Errors keep the points. Error text is at most two lines. The Try again button stays primary (green): it is the main action of a recoverable error, and a yellow button would read as a warning.
- Tone: calm, short sentences, no exclamation marks.
- Streak: shown as 🔥 and the number of active days in the chain. Let D be the last active day: the streak is alive through D+6. On D+5 the pill shows "Ends tomorrow" and on D+6 "Ends today", in `on-warning-container` on a `warning-container` background. From D+7 the streak is 0 and the pill is hidden.
- Profile and settings are one sheet: weight (kg), Appearance (System, Light, Dark; System is the default), Privacy Policy.
- Light and dark themes, switchable by the user.

## Layout (both platforms)

- Map fills the screen. Profile button top left (48 dp Android, 44 pt iOS), streak pill next to it. No Reset button at the top right.
- Bottom stack above the navigation: the Google logo (left) and the zoom buttons + and − (right), then the panel. The panel never covers the logo or the zoom buttons.
- Panel: `surface-container`, `radius-xl`, 16 padding, `elevation-2`. Inside, top to bottom: "Activity type" label, the type selector, the state content.
- Type selector: a track in `surface-variant` with three segments, icon above label, the selected one filled `primary`. Same on both platforms.
- Buttons: `radius-full`, 48 dp tall on Android and 50 pt on iOS. Primary buttons (`primary`) carry the main action. Reset is tonal (`secondary-container`). Start shows a play icon; Generate route and Try again have no icon.
- Map overlays: start pin in `primary`, numbered waypoint pins in `waypoint` with a white outline, route line `primary` 6 solid, preview line `on-surface-variant` 3 dashed 7 on 7 off. The pin hit area is at least 44 dp / pt.
- Map style follows the theme: Google's default light style, and a dark style in dark theme.

## States

### route.empty-no-type
No points, no type. Hint "Choose an activity type to start." Start is disabled. No streak badge until the first saved activity.

### route.empty-type
No points, type chosen. Hint "Tap the map to plan a route, or start right away." Start (with play icon) is enabled and begins from the current location.

### route.placing
1 or 2 points. Counter "2 of 3 points", hint "Tap a point to remove it", a 3-segment progress bar, Reset. Start is hidden. Dashed preview line from the start pin through the points.

### route.ready
3 points. "3 points placed", Reset and Generate route. The dashed line closes back to the start pin.

### route.ready-no-type
3 points and no type. Hint "Choose an activity type first." Generate route is disabled.

### route.generating
Request in flight. Spinner and "Generating your {type} route…". The selector is dimmed to 50% and cannot be changed. Reset is hidden. The dashed line stays.

### route.routed
The solid route is shown. "4.2 km" with the label Distance, "≈ 25 min" with the label "Estimated time · {type}". Reset and Start.

### route.error-offline
Banner in `error-container`, two lines at most: "No connection. Your points are kept." Reset and Try again. Other errors use the same banner: "No cycling route found here." and "Location permission is off." (the latter with a Settings button). Points and the dashed line are kept.

### route.profile-settings
One sheet. Android: modal bottom sheet, title "Profile and settings", outlined Weight (kg) field with helper "Used to estimate calories.", Appearance selector (System, Light, Dark), Privacy Policy row, Cancel and Save. iOS: native sheet with the title in the navigation bar, Cancel and Save at its sides, a grouped Weight row, the Appearance selector, a grouped Privacy Policy row. Choosing a theme applies it at once, behind the sheet too, and saves it at once. Save and Cancel concern the weight only: Save is enabled for a valid weight, Cancel discards an unsaved weight and does not undo a theme the user chose.

## Edge cases

- The type changes while a route exists: clear the route, show the dashed line, regenerate when the user presses Generate route (route.ready) or immediately if it was already generated (route.generating).
- Dark theme: the waypoint pin keeps its color. The route line uses `primary` of the active theme.
- The theme choice cannot be saved: the previous theme comes back and the sheet shows its error line.
- Location permission off: no start pin; Start without a route is disabled with an explanation, and the banner offers Settings.
- Large text: panel text wraps, buttons grow in height, the panel scrolls if it exceeds half of the screen.

## Platform notes

- Android: Material 3. Colors from `tokens.json` through `lightColorScheme` and `darkColorScheme`. Navigation bar with the `secondary-container` indicator. Icons: Material Symbols rounded 24 dp.
- iOS: floating tab bar (the system tab bar), SF Pro with Dynamic Type, native sheet. The designs use drawn stand-ins for icons; use SF Symbols: `figure.run`, `bicycle`, `figure.walk`, `map`, `clock.arrow.circlepath`, `person`, `plus`, `minus`, `arrow.counterclockwise`, `play.fill`, `chevron.right`.
- Text sizes in the design are in dp on Android and pt on iOS.

## Not in this design

The streak calculation and its notifications, the statistics screen with charts, the History screen, and Tracking. This spec only fixes how the streak looks on Route.
