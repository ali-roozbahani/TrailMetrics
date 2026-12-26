# Tracking screen: pictures for the designer's review

The iOS Tracking screen as built by the epic `docs/epics/tracking-redesign.md` at its planned stop after wave 6, portrait only.
This branch is for looking at the pictures; it is not merged. Taken on the iPhone 17 simulator, on the epic's local commit `a6a4d85c`.

Each picture is `ios/ios-<light|dark>-<state>.png`; the state is the id in `design/tracking/spec.md`. Added to those ids:
`tracking.map-moved-3d`, and `large-` for the largest text size (paused, map-moved, stop-sheet).

Android is not here: its new layout and its 2D/3D view are not built yet.

Known, not to be reported again:

- At the largest text size the Re-center icon is taller than its button. It is fixed in the next iOS subtask.
- The time and the average speed in `tracking.completed` come from the test, which walks the route in no time.
- No picture shows a planned route beside the recorded path while recording: no test scenario has that yet.

Where the spec is silent, please decide:

1. An error message under Back has an "OK" and no timer. Is that right?
2. Before the first fix, and when recording could not start, a location dot stands at the start point. Keep it?
3. The label is "Avg. Speed" as before; the spec writes "Avg. speed". Which one?
4. The 2D/3D button, pressed while the map is moved, turns the map where it is and does not start following. Is that right?
