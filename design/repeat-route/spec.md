# Repeat route: design spec

design_id: repeat-route
roadmap_step: P4
board_records: repeat-route

Source of the visuals: `design/repeat-route/index.html` (all states, Android and iOS, light and dark). Colors, type, spacing, radii and shadows: `design/tokens.json` (no new token). Everything not named here is as in `design/route/spec.md`. State ids are stable: plans and reviews refer to `design/repeat-route/spec.md#<state-id>`.

## Goal

"Repeat route" in Detail opens the Route screen with that activity's route, ready to start.

## Owner decisions (2026-12-23)

- The line is the planned route if the activity has one, otherwise the recorded path. No waypoints.
- The type of the original activity is preselected; the user can change it.
- An unfinished plan on Route (points or a route) is replaced without a question.
- A tap on the map does nothing while a repeated route is shown. Reset is the way to a new plan.
- Start is enabled only within 200 m of the nearest point of the line. Farther away a warning says why.

## Layout

The Route screen with its usual panel. Panel, top to bottom: type selector, Distance and Estimated time (as in route.routed), the warning when too far, Reset and Start.

The line is `primary` 6 solid, with no marker on either end. The current location is shown with the same pin as on the rest of the Route screen (route.empty-type), and no location dot. The pin moves when the location changes, a tap on it does nothing, and there is no pin until the location is known or while the permission is off. The camera fits the line only, so the pin can be outside the view when the user is far away.

The warning is a box in `warning-container` with text in `on-warning-container`, `radius-lg`, 12 / 16 padding: "You're too far from this route. Move closer to start."

## States

### repeat.near
At most 200 m from the line. Start enabled. Tracking opens with the shown line as its planned route.

### repeat.type-changed
Changing the type keeps the line and the distance and updates the estimated time. No directions request.

### repeat.too-far
More than 200 m from the line. Warning shown, Start disabled.

### repeat.locating
No location yet: Start disabled, the line "Finding your location…", no warning.

## Behaviour

- The camera fits the whole line into the area above the panel when the route opens. It does not move to the current location by itself while the repeated route is shown.
- Distance to the route is measured from the current location to the nearest point of the line, segments included, not only to its stored points. It is checked again whenever the location changes on this screen and when the screen comes back to the foreground.
- Reset removes the line, keeps the chosen type, returns to route.empty-type and moves the camera to the current location.
- A recorded path with pauses has several segments. They are joined in order into one line, so a gap shows as a straight piece. Distance is the length of the line shown.
- The repeated route is kept like a route plan: it comes back after the app was closed.
- An activity whose line has fewer than 2 points cannot be repeated: the button in Detail is disabled.

- A closed loop (first and last point within 50 m) is tracked from the point of the loop nearest to the user, in the line's own direction, and ends back there. It does not count as completed right at the start. An open line is tracked as it is.
- A long recorded path is simplified: points that change the line by no more than about 5 m are removed, with at most 1,000 points (a very long path may need a larger tolerance).

## Edge cases

- Location permission off: the line stays; the banner and Settings button of the Route spec are shown, Start is disabled, no distance warning.
- Large text: as on Route; the panel scrolls, the warning is never cut off.
- The activity is deleted afterwards: the repeated route on Route stays.
