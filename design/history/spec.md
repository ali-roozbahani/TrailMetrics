# History and Detail: design spec

design_id: history
roadmap_step: P6
board_records: none

Source of the visuals: `design/history/index.html` (all states, Android and iOS, light and dark). Colors, type, spacing, radii and shadows: `design/tokens.json` (no new token). State ids are stable: plans and reviews refer to `design/history/spec.md#<state-id>`.

## Goal

History is where the user looks back at what they did. The map image is how they recognise a trip; the numbers show how they are doing. Detail shows one activity in full. Statistics and charts are not part of this design (roadmap P7).

## Owner decisions (interview of 2026-12-22)

- The shown values stay: History distance, duration, calories; Detail distance, duration, average speed, calories.
- The delete button on the History card is removed; deleting from History is a swipe.
- Cards keep the map image, more compact, with the information over the image on a gradient, readable in light and dark.
- The empty state has a text and a button that opens Route.
- Both screens follow the app's new theme.
- History card: the date is at the top right, larger than before. The values are spread across the card and centred, texts included.
- Both screens show every value with the same component: icon and label, the value under them, centred.
- Detail: the date is aligned to the end of the row.
- Cards are clearly separate from the screen background, with the theme's colors and little elevation (Material 3).

## Designer's decisions

- Activities are grouped by month, with a header per month.
- Both screens get the Route screen's surfaces: a full-screen map with a floating panel on Detail, pills and round buttons.
- Detail shows the activity type and date, which it did not show before.
- Delete stays on Detail as a button.

## Layout

### History card
Height 200 (dp / pt), `radius-lg`, `surface-container-highest`, `elevation-1`, 12 between cards, 16 screen margin. Map image fills the card (crop). Type chip top left and date and time top right, both on `surface`, 14 sp / pt medium. Bottom overlay: the three values in three equal columns. Overlay background: a vertical gradient of `surface-container-highest`, from transparent at its top to 90% at 32% of its height and solid at the bottom; text starts below the 32% line. The route in the image stays visible above the overlay: the crop shows the image's center at about 38% of the card height.

### Metric component
One component for both screens: a row of icon (14) and label (`body-small`, `on-surface-variant`), the value under it in bold, both centred. History value 18, Detail value 24.
Without an image: `surface-container-highest` with a map icon.

### Detail panel
The map fills the screen. Back top left, Delete top right (48 dp / 44 pt, `surface`). Panel at the bottom: `surface-container`, `radius-xl`, 16 padding, `elevation-2`. Top to bottom: type chip at the start and date with year at the end of one row, the four values in two columns, the legend, "Repeat route" (primary pill).
The camera fits the whole recorded path and planned route into the area above the panel. The map appears already at the route; a world view is never shown.

## States

### history.list
Title "History" at the top leading corner on both platforms; on iOS it is the native bar's inline large title. Newest first, month headers ("December 2026").

### history.swipe
Swiping a card to the left shows a Delete action: on `error` on Android, the system's standard destructive style on iOS. The action, or a full swipe, opens the confirmation; nothing is deleted without it. Screen readers get a "Delete" action on the card.

### history.delete-confirm
The existing confirmation dialog, unchanged in wording. Cancel closes the swipe.

### history.empty
Icon, "No activities yet", "Your runs, rides and walks appear here after you finish them.", button "Go to Route" (opens the Route tab).

### history.detail
Recorded path in `primary` (one line per segment, as today), planned route in a quiet line under it, start marker. Legend "Your path" and "Planned route".

### history.detail-no-plan
No planned route: no planned line and no legend.

### history.detail-delete-confirm
The same dialog. After Delete the screen closes.

## Unchanged

Loading indicators, error messages (snackbar on Android, alert on iOS), the number formats and their placeholders.

The fallback for an activity that cannot be loaded ("Activity Not Found") is not a state of this design: the user does not reach it in normal use (after Delete the screen closes, back to History). It keeps its text and gets the same Back button as Detail, so it is never a dead end.

## Repeat route

The button's behaviour is roadmap P4: `design/repeat-route/spec.md`. It opens the Route tab with the activity's route; History keeps its place. It is disabled for an activity whose line has fewer than 2 points.

## Large text

No label is cut off. The card grows with its text, the date moves under the chip and the three values wrap; the Detail panel is capped at half of the screen and scrolls, and its two columns may become one.

## Platform notes

As in `design/route/spec.md`: Material 3 and the navigation bar on Android; SF Pro with Dynamic Type, SF Symbols and the system tab bar on iOS, with the system's swipe action.

## Built (P6, #704)

History and Detail are built as above on both platforms.

- iOS swipe: the system's destructive style was kept because the label on `error` was hard to read in dark (1.70:1 against 3.43:1; light 3.57:1).
- The History title and the Android map were corrected after the owner's check (decisions of 2026-12-22).

The map image saved at Finish shows the whole route, inside the part of the History card that the overlay does not cover (#708). Images saved before stay as they are.
