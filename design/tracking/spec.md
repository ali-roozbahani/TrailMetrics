# Tracking screen: design spec

design_id: tracking
roadmap_step: P5
board_records: tracking-redesign

Source of the visuals: `design/tracking/index.html` (all states, Android and iOS, portrait and landscape, light and dark). Colors, type, spacing, radii and shadows: `design/tokens.json`, plus one new token `location` (light `#1a73e8`, dark `#4f93fa`). Where `index.html` and this spec differ, this spec wins. State ids are stable: plans and reviews refer to `design/tracking/spec.md#<state-id>`.

## Goal

Record an activity while the map stays as large as possible, follow a route in 2D or 3D, and end every session by saving or discarding it on purpose.

## Owner decisions (2026-12-24 and 2026-12-25)

- Stop and back open one sheet with Save, Resume and Discard. There is no separate Save button while recording.
- Save needs at least 200 m of recorded distance. Below that the sheet offers Resume and Discard and says why.
- Stop in the notification (Android) and in the Live Activity (iOS) no longer discards: it pauses, opens the app and shows the same sheet.
- A planned route that is completed ends the recording by itself and shows Finish and Discard. A session without a plan ends only through Stop.
- 3D is the default (2026-12-31). 3D tilts the map and turns it with the arrow.
- The live location on Tracking is a blue (`location`) arrow in both views: flat in 2D, solid-looking in 3D. The start pin on Route stays green.
- In 3D the arrow and the map follow where the phone points (compass) and turn at once, without waiting for the next fix (2026-12-29).
- In 2D the arrow does not follow the phone: it points along the current path (2026-12-29).
- 3D is zoomed closer than 2D, so that the tilt and the buildings show and the planned route ahead stays readable (2026-12-29).
- Near the planned route, the arrow and the recorded line are drawn on the route; the recorded positions, distance, speed and calories stay the real ones (2026-12-29).
- Position noise is not recorded (2026-12-29).
- Moving the map by hand stops the camera from following until Re-center is pressed.
- The screen stays on while the Tracking screen is open.
- Recording starts when the screen opens; there is no second Start.
- Metrics are compact and at the top, centered, in portrait and landscape; every label has a small icon.
- On Tracking the arrow and the lines grow and shrink with the map's zoom (2026-12-31).
- The planned route and the recorded path are thick lines (2026-12-30).
- Zoom in and Zoom out buttons at the bottom end of the map (2026-12-30).
- iOS uses the same margins as Android; buttons do not sit farther from the edges on iOS.

## Layout

The map fills the screen. No navigation bar.

- Metrics card: `surface-container`, `radius-lg`, `elevation-2`, centered horizontally at the top, one row of four cells (Distance, Time, Speed or Avg. speed, Calories): value 18 medium, under it a 12 icon and the label at 11. Icons: route (Distance), clock (Time), gauge (Speed), flame (Calories); Material Symbols on Android, SF Symbols on iOS. In portrait it is 12 from the sides and below the status bar.
- Back button (48 dp / 44 pt, round, `surface`) under the card on the left; the 2D/3D button, same size, on the right. The 2D/3D button names the view it switches to.
- Icons in the round map buttons, on every screen that has them: 24 dp on Android; 17 pt semibold on iOS, growing with the text size up to about 23 pt while the button stays 44 pt.
- Zoom in and Zoom out, one vertical group of two buttons (48 dp / 44 pt each, `surface`, divided by an `outline` line) at the bottom end, directly above the bottom controls or card, its end edge level with theirs; "Re-center", when shown, is to its left, bottom edges level. Hidden only in tracking.not-started.
- Paused chip (`warning-container`) centered under the card.
- Controls at the bottom: two equal buttons, 56 high. Pause (`warning`) and Stop (`error`); when paused, Resume (`primary`) and Stop.
- The Google logo sits above the controls on the left and is never covered.
- Error messages (snackbar) appear under the Back button row.

Landscape: the metrics card is centered at the top, at most 420 wide, still one row; the Back button is at the top left and the 2D/3D button at the top right, both level with the card; the paused chip stays centered under the card; the controls are at the bottom right, at most 320 wide; the Google logo is at the bottom left. The finish card and the sheets are centered, at most 420 wide. On Android the status bar is hidden in landscape.

Margins, the same on both platforms: 12 at the sides and 24 at the bottom in portrait; 16 at the sides and bottom and 12 at the top in landscape. In landscape they are measured from the screen edges, not from the side safe areas; nothing may end up under the camera cutout or Dynamic Island.

Only this screen turns to landscape; all other screens stay portrait, on both platforms.

## States

### tracking.waiting
The screen has opened and no fix has arrived: the map is on the start point with no arrow, zeros in the card, Pause disabled, Stop enabled, the chip "Finding your location…".

### tracking.not-started
Recording could not start (permission refused or location unavailable). Back, the error message and a primary Start button that tries again. No sheet on back.

### tracking.recording-2d
North is up. The camera follows the location. The location is a flat blue arrow with a white outline that points along the current path (see Direction). A planned route is `outline`, the traveled part and the recorded path `primary`.

### tracking.recording-3d
The camera is tilted (about 60 degrees), zoomed closer than 2D (starting value: zoom 17.5; 2D stays 15), turns with the compass heading (see Direction) and keeps the location in the lower third. Buildings are shown. The location is a solid-looking blue arrow: a shadow, side walls, two shaded faces and a white outline, as drawn in `index.html`; it lies on the map, points along the compass heading and is never covered by a route or path line. No turn instructions.

### tracking.off-route
A planned route exists and the location is farther than about 20 m from it: the arrow and the recorded line are at the recorded positions. The route keeps its colors.

### tracking.map-moved
After a pan, rotation or tilt by hand the camera stays where the user left it and a "Re-center" button (icon and text) appears above the controls. It resumes following in the chosen view. A pinch zoom alone keeps following at the new zoom.

### tracking.paused
Chip "Paused". The card shows the average speed. Resume and Stop.

### tracking.stop-sheet
Opened by Stop, back, or the notification / Live Activity Stop. Recording is paused while it is open. Title "Stop tracking?", a line with distance and time, Save (primary), Resume (tonal), Discard (text, `error`). Resume continues recording. Closing the sheet (swipe down, tap outside, system back) returns to the state before Stop. Save saves and leaves the screen.

### tracking.stop-sheet-short
Under 200 m: no Save button, the line "Record at least 200 m to save." (the distance in the user's units), Resume and Discard.

### tracking.discard-confirm
Discard asks: "Discard this recording?" / "The recording will be deleted and cannot be recovered." Cancel, Discard. It deletes and leaves the screen.

### tracking.completed
The planned route is completed: recording has stopped. Card "Route completed" with Discard and Finish at the bottom. A completed planned route can be saved at any distance. Back leaves the screen without a sheet; the finished session stays stored and is offered again, as today.

## Behaviour

- The 2D/3D choice is remembered for the next sessions. 3D is shown until the user has chosen.
- Direction, 2D: the direction of travel; when the arrow is drawn on the planned route, the direction of the route there, in the direction of progress. The phone's orientation has no effect. Before a direction is known the arrow points north.
- Direction, 3D: the direction the top of the screen points to (compass, relative to true north), in portrait and landscape. When the compass is missing or unreliable it is the direction of travel; before either is known, north.
- Turns of the arrow and the map are smooth, without jitter.
- Size with zoom, Tracking only: one factor scales the arrow and the lines in both views. Factor = 1 + 0.2 × (zoom − opening zoom of the view: 15 in 2D, 17.5 in 3D), kept between 0.6 and 1.4. At the opening zoom the factor is 1; one press of a zoom button changes it by 0.2 until it reaches a limit. It follows a pinch too. It may change in small steps (each below 1 dp / pt), so that nothing is redrawn while the step stays the same.
- Arrow, both views, at factor 1: 2D about 22 × 26, 3D about 42 wide.
- Lines: the planned route, the recorded path and the traveled part are 8 wide (dp / pt) at factor 1. On Route, History detail and the saved map image they are always 8 wide. The arrow on the saved map image is at factor 1 too.
- Zoom buttons: one press changes the zoom by one level, smoothly. It behaves as a pinch: following goes on, and the zoom is kept for the view it was changed in. On a map moved by hand it zooms about the middle and does not start following.
- The arrow is made from vector shapes or rendered at the screen's density, sharp on every device.
- Recorded positions: a position with poor accuracy, an impossible jump and the jitter of a standing user are not recorded and add no distance.
- Drawing on the route: within about 20 m of the planned route, the arrow, the camera and the recorded line are drawn on the route, following the direction of progress (a loop or a crossing does not make it jump ahead or back), without flicking between the two near the limit. This changes the drawing only, the same on the live map, in the details map and in the saved map image; stored positions and every number stay the real ones.
- A restored session (after the app was closed) opens paused, as today; nothing starts by itself.
- The saved activity and its map image are the same for every way of saving.
- "Stop & Exit" and its dialog are removed.

## Edge cases

- Large text: the metrics card breaks into two rows of two; buttons stack when they do not fit side by side; sheets scroll.
- Location permission removed while recording: unchanged from today.
- Dark theme: the dark map style, `location` dark value, white outline on the arrow.

## Not in this design

Turn-by-turn or voice directions, pace, pause or resume buttons in the notification (P8), landscape on other screens.
