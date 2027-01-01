# Tracking notification: design spec

design_id: notification
roadmap_step: P8
board_records: notification-controls

Source of the visuals: `design/notification/index.html` (Android notification and iOS Live Activity, light and dark). Colors, type, spacing and radii: `design/tokens.json`, with one new token `warning-text` (light `#7a5900`, dark `#ffdf99`). Where `index.html` and this spec differ, this spec wins. State ids are stable: plans and reviews refer to `design/notification/spec.md#<state-id>`.

## Goal

Pause, resume and stop a recording without opening the app, and see the same information in the same layout on Android and iOS.

## Owner decisions (2027-01-01)

- Recording shows Pause and Stop; paused shows Resume and Stop.
- Android and iOS look alike.
- The controls are small, centered text buttons on their own row, not large filled buttons.
- Android has one form of the notification, as far as the system allows it.
- Stop keeps its behaviour of `design/tracking/spec.md#tracking.stop-sheet`: it pauses, opens the app and shows the stop sheet.

## Layout

Both platforms, top to bottom:

1. Header: the activity type's name (Running, Cycling, Walking) and, when there is one, the state text. iOS: the activity icon and the name at the start, the state text at the end. Android: both in the system's header row, next to the app name (no row of their own).
2. Metrics: three equal cells, Distance, Time, Speed: the value (16), under it a 12 icon and the label (11). Icons as on the Tracking screen (route, clock, gauge). Values use tabular digits and are formatted as in the app.
3. Controls: on a row of their own, centered, two bold text buttons without fill, border or icon: Pause (`warning-text`) or Resume (`primary`), then Stop (`error`). In the Dynamic Island, which is always dark, the dark values are used, and Pause is `warning`.

Text and background come from the system (Android notification) or `surface-container` and `on-surface` (iOS, as today). The button colors come from the tokens.

## States

### notification.waiting
Before the first fix: state text "Finding your location…", zeros, Time 0:00 and not running, Pause disabled, Stop enabled.

### notification.recording
No state text. Time runs by itself. Pause and Stop.

### notification.paused
State text "Paused". Time stands still. The third cell is "Avg. speed" with the session's average. Resume and Stop.

### notification.island
iOS only. Expanded: Distance at the start, Time in the middle, Speed or Avg. speed at the end, the two buttons below; no Open button, a tap on the island opens the app. Compact: the activity icon and the distance; when paused the pause icon replaces the activity icon. Minimal: the activity icon, or the pause icon when paused.

### notification.stale
iOS only, unchanged: "Tracking stopped", "Tap to open TrailMetrics and continue." The Stop button in the header stays as today.

## Behaviour

- Pause and Resume act at once, with the app in the background and with the screen locked, and do not open it.
- The app's Tracking screen and the notification always show the same state.
- A paused session stays correct in the notification for as long as it is paused: it must not turn into notification.stale while the session can still be resumed.
- A button that no longer fits the state (pressed twice, or after the session ended) does nothing.

## Platform notes

- Android: a custom content layout inside the system's decorated style (the header with app icon and name stays the system's; activity name and state go into its sub text, placed by the system). The layout above is the expanded form and the only designed one; buttons have a touch height of at least 48 dp. The system can still collapse any notification: the collapsed form then shows only the header and one line "2.41 km · 14:32 · 10.1 km/h", without buttons.
- iOS: the lock screen Live Activity carries the layout above and stays within 160 pt; buttons have a touch height of at least 44 pt.
- With large text the values shrink to stay on one line; the buttons stay.

## Not in this design

The route-completed notification and the notice after a restart (both unchanged), a watch, widgets, other metrics.
