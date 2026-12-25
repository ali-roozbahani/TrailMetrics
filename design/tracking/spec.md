# Tracking screen: design spec

design_id: tracking
roadmap_step: P5
board_records: tracking-redesign

Source of the visuals: `design/tracking/index.html` (all states, Android and iOS, portrait and landscape, light and dark). Colors, type, spacing, radii and shadows: `design/tokens.json`, plus one new token `location` (light `#1a73e8`, dark `#5b9cff`). Where `index.html` and this spec differ, this spec wins. State ids are stable: plans and reviews refer to `design/tracking/spec.md#<state-id>`.

## Goal

Record an activity while the map stays as large as possible, follow a route in 2D or 3D, and end every session by saving or discarding it on purpose.

## Owner decisions (2026-12-24 and 2026-12-25)

- Stop and back open one sheet with Save, Resume and Discard. There is no separate Save button while recording.
- Save needs at least 200 m of recorded distance. Below that the sheet offers Resume and Discard and says why.
- Stop in the notification (Android) and in the Live Activity (iOS) no longer discards: it pauses, opens the app and shows the same sheet.
- A planned route that is completed ends the recording by itself and shows Finish and Discard. A session without a plan ends only through Stop.
- 2D is the default. 3D tilts the map, turns it with the direction of travel and shows an arrow instead of the dot.
- The live location on Tracking is blue (`location`), dot and arrow alike. The start pin on Route stays green.
- Moving the map by hand stops the camera from following until Re-center is pressed.
- The screen stays on while the Tracking screen is open.
- Recording starts when the screen opens; there is no second Start.
- Metrics are compact and at the top, centered, in portrait and landscape; every label has a small icon.
- iOS uses the same margins as Android; buttons do not sit farther from the edges on iOS.

## Layout

The map fills the screen. No navigation bar.

- Metrics card: `surface-container`, `radius-lg`, `elevation-2`, centered horizontally at the top, one row of four cells (Distance, Time, Speed or Avg. speed, Calories): value 18 medium, under it a 12 icon and the label at 11. Icons: route (Distance), clock (Time), gauge (Speed), flame (Calories); Material Symbols on Android, SF Symbols on iOS. In portrait it is 12 from the sides and below the status bar.
- Back button (48 dp / 44 pt, round, `surface`) under the card on the left; the 2D/3D button, same size, on the right. The 2D/3D button names the view it switches to.
- Paused chip (`warning-container`) centered under the card.
- Controls at the bottom: two equal buttons, 56 high. Pause (`warning`) and Stop (`error`); when paused, Resume (`primary`) and Stop.
- The Google logo sits above the controls on the left and is never covered.
- Error messages (snackbar) appear under the Back button row.

Landscape: the metrics card is centered at the top, at most 420 wide, still one row; the Back button is at the top left and the 2D/3D button at the top right, both level with the card; the paused chip stays centered under the card; the controls are at the bottom right, at most 320 wide; the Google logo is at the bottom left. The finish card and the sheets are centered, at most 420 wide.

Margins, the same on both platforms: 12 at the sides and 24 at the bottom in portrait; 16 at the sides and bottom and 12 at the top in landscape. In landscape they are measured from the screen edges, not from the side safe areas; nothing may end up under the camera cutout or Dynamic Island.

The iOS portrait lock is lifted for this screen only; other iOS screens stay portrait.

## States

### tracking.waiting
The screen has opened and no fix has arrived: zeros in the card, Pause disabled, Stop enabled, the chip "Finding your location…".

### tracking.not-started
Recording could not start (permission refused or location unavailable). Back, the error message and a primary Start button that tries again. No sheet on back.

### tracking.recording-2d
North is up. The camera follows the location. The location is a blue dot with a white outline. A planned route is `outline`, the traveled part and the recorded path `primary`.

### tracking.recording-3d
The camera is tilted (about 55 degrees), turns with the heading computed from consecutive points, and keeps the location in the lower third. The location is a blue arrow pointing along the heading. While standing still the last heading is kept; before one is known north is up. No turn instructions.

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

- The 2D/3D choice is remembered for the next sessions.
- A restored session (after the app was closed) opens paused, as today; nothing starts by itself.
- The saved activity and its map image are the same for every way of saving.
- "Stop & Exit" and its dialog are removed.

## Edge cases

- Large text: the metrics card breaks into two rows of two; buttons stack when they do not fit side by side; sheets scroll.
- Location permission removed while recording: unchanged from today.
- Dark theme: the dark map style, `location` dark value, white outline on the dot and arrow.

## Not in this design

Turn-by-turn or voice directions, pace, pause or resume buttons in the notification (P8), landscape on other screens.
