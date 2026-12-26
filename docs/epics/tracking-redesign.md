# Epic: The Tracking screen matches its design on Android and iOS, in 2D and 3D, portrait and landscape

- **Slug:** tracking-redesign
- **Integration branch:** feature/epic/tracking-redesign
- **Goal:** On both apps the Tracking screen works and looks as `design/tracking/spec.md` describes: recording starts when the
  screen opens; Stop, Back and the Stop of the notification and of the Live Activity pause the recording and open one sheet with
  Save, Resume and Discard; a session of at least 200 m can be saved, a completed planned route at any distance; the map can be
  followed in 2D or 3D, a pan stops the following until Re-center is pressed; the live location is blue; the metrics are one compact
  row at the top; the screen stays on; and the screen works in landscape, on iOS too, where the other screens stay portrait.
- **Out of scope:** what the spec lists under "Not in this design" (turn-by-turn, pace, pause and resume in the notification, landscape on
  other screens); the route-progress rule that looks 10 points ahead (the owner's note in the roadmap, P5); the record
  `android-tracking-service-restart-and-battery-killing`; the database schema; any file under `design/`.
- **Approved by:** the owner, 2026-12-25, by merging the PR that adds this plan (`/docs/epics/` is a protected path), with the answers under "Questions for the owner"
- **Roadmap step:** P5
- **Design ids:** tracking
- **Board records:** tracking-redesign
- **Status:** planned

## Why an epic

The change needs shared rules first (what can be saved, what a Stop request does, the heading, the remembered view), then a screen on
each platform whose paths are disjoint, so each pair runs in parallel. `main` should not hold a Stop that saves on one app and discards
on the other.

## Decisions

The owner's decisions of 2026-12-24 and 2026-12-25 are in the spec, "Owner decisions", and are not repeated here. Approved with this plan:

- **D1** The save rule lives in `domain`: a Paused session is saveable from 200 m of recorded distance on, a Finished one always (only a
  completed planned route becomes Finished). Both apps ask it.
- **D2** Save from the sheet saves the Paused session as it is. It never passes through Finished, so a failed save leaves the sheet's session
  paused and stored, not a "Route completed" card. The stored session is cleared only after the activity is saved, as today.
- **D3** The request to stop is state of `TrackingSessionManager`, not of a screen: it pauses, remembers whether the session was recording,
  and stays until Resume, close, Save or Discard. The sheet therefore survives a rotation, and the notification, the Live Activity, Back
  and the Stop button all use the one path. It is not stored: after process death the session is simply Paused.
- **D4** Recording starts by itself once per opened screen, and only when it was opened with Start on Route, no session is held and the stored
  session has been read. A restored session, a rotation and a screen that Android rebuilds after process death never start one.
- **D5** Recorded time starts with the first location fix, so the card can show zeros while waiting without jumping later. Today it
  starts with the tap on Start. (Question Q1.)
- **D6** "Location unavailable" while waiting (the existing threshold of 3 reports in a row) ends the empty session and shows `tracking.not-started`.
  After the first fix it stays an error message, as today.
- **D7** The heading is a pure function in `domain`: it changes only once the location is 5 m or more from the point of the last change, so
  noise while standing does not turn the map. 5 m is a starting value; the owner's ride test may change it.
- **D8** The 2D/3D choice is stored in the key-value storage, as the theme choice is. No schema change.
- **D9** The map's own zoom buttons and compass are off on Tracking: the spec's layout has no place for them.
- **D10** The picture saved with the activity is always taken flat and north up with the whole path in view, whatever view was shown.
- **D11** Android asks for the location first and for notifications after that answer, because both would otherwise appear when the screen opens.
- **D12** A test file outside a subtask's paths, under `androidApp/` or `iosApp/` and not protected, may be changed when its only change is what the
  subtask made stale (a locator, an assertion, a class name). The hand-back lists each one. (As D13 of route-redesign.)
- **D13** Screenshots of every state are taken by S3 with classes run on demand, committed on the integration branch, embedded in the epic PR by
  commit SHA and removed in the next commit, so `main` gets none.

- **D14** No location dot (or arrow) on the map before the first fix, nor when recording could not start (owner, 2026-12-26, after the look at the
  iOS pictures). Android in A4, iOS in I6.
- **D15** From the same look: the iOS error message keeps its OK and has no timer, the label is "Avg. Speed", and 2D/3D on a map moved by hand
  does not start the following again; both platforms where it applies. The Android pictures go to the same review branch when the screens are built, and
  the run does not stop for them. A3's two skill files were added to its paths on the same day.

## Questions for the owner

The plan is written with the recommended answers. Merging it accepts them; another answer is a change of the plan before the run.

- **Q1** Does recorded time start with the first location fix (D5)? Recommended: yes. Otherwise the time jumps from 0 to the waiting time when the
  first fix arrives, and the wait lowers the average speed.
- **Q2** On a locked Android phone the notification's Stop can pause only after the phone is unlocked: Android lets a notification button either open
  the app or do background work, not one after the other. Recommended: accept it; recording goes on until the unlock, and the sheet's
  Discard and Save are then as always.
- **Q3** Should the run stop once for the designer's look at screenshots, after wave 6, when the whole portrait and 3D behaviour is built?
  Recommended: yes. In route-redesign that stop found four points (D15 to D18 there).

- **Q4** May `IOS_UI_LIMIT` rise from 1500 s to 2100 s in I1? The iOS UI suite took 1220 s in the gate of 2026-12-25 (62 tests run, 28 on-demand ones
  skipped), 81 % of the limit, and this epic adds tests. Recommended: yes. 2100 s is an estimate: 1220 s, about 500 s for the new tests, and the
  350 s of headroom the file keeps. Without it a gate of this epic can stop on time alone.

## Subtasks

```yaml
- id: S1
  title: Add the shared rules of stopping, saving, waiting, heading and the remembered map view
  branch: feature/tracking-redesign-shared
  skills: [tm-kmp-shared, tm-testing, tm-robustness]
  depends_on: []
  gate_with: []
  duties:
    - The stored session stays until its activity is saved or it is discarded.
    - A Stop request in a process that was just launched restores the stored session first, under the store's lock.
  allowed_paths:
    - domain/src/**
    - data/src/commonMain/kotlin/dev/roozbahani/trailmetrics/data/settings/**
    - data/src/commonMain/kotlin/dev/roozbahani/trailmetrics/data/di/**
    - data/src/commonTest/**
    - data/src/androidHostTest/**
    - shared/src/**
    - shared-uitest/src/**
    - config/swift-api/**
    - androidApp/core-testing/src/**
    - androidApp/feature-tracking/src/test/**
    - androidApp/app/src/test/**
    - iosApp/Packages/TestSupport/Sources/**
    - iosApp/Packages/Tracking/Tests/**
  design: no design (no UI)
  ui_risk: every later subtask builds on these rules, and D5 changes the time both apps show
  acceptance:
    - A function on TrackingState says whether the session can be saved. Cases 199.9 m, 200 m, a Finished session at 0 m, Tracking and Idle.
    - The manager has a StateFlow of the open stop request, requestStop(), closing it (back to Tracking only when it was recording), and a way to clear
      a saved Paused session. Resume, Discard and Save close the request. requestStop() on Idle or Finished opens nothing.
    - A suspending requestStop variant for a launched process restores first; with nothing stored it does nothing. It is annotated with @Throws.
    - A function says whether a Tracking session still waits for its first fix; the recorded time starts at that fix (D5).
    - The heading is null before 5 m of movement, is right for the four directions and across north, and is kept while standing (D7).
    - The map view choice has a repository like ThemeModeRepository, 2D as default and as answer to an unreadable value, a Koin binding and a KoinHelper property.
    - Additive for the UI: availableControls keeps its answers, so today's screens behave as before except for D5.
    - The new Kotlin declarations Swift sees are listed under "Named by the plan" and the dump in config/swift-api/ is written.
  tier2: kotlin.test cases for each statement on the Android host and the iOS simulator; KoinGraphAndroidTest and KoinGraphIosTest cover the binding.

- id: A1
  title: Android Stop and Back open the stop sheet with Save, Resume and Discard
  branch: feature/tracking-redesign-android-stop-sheet
  skills: [tm-android, tm-robustness, tm-testing, design-folder]
  depends_on: [S1]
  gate_with: []
  duties:
    - A repeated tap on Save writes one picture and one activity.
    - A failed save keeps the session and its picture file for the retry.
    - Leaving the screen during a save deletes the unfinished picture file.
  allowed_paths:
    - androidApp/feature-tracking/src/**
    - androidApp/app/src/androidTest/**
    - androidApp/app/src/test/**
  removes:
    - name: "dialog_exit_tracking"
  design: design/tracking/spec.md#tracking.stop-sheet, design/tracking/spec.md#tracking.stop-sheet-short, design/tracking/spec.md#tracking.discard-confirm
  ui_risk: every later Android subtask builds on this sheet
  acceptance:
    - Stop and Back (button and system) while recording or paused pause the session and open the sheet with title, distance and time.
    - Closing the sheet returns to the state before Stop; Resume records; Save saves and leaves; Discard asks, deletes and leaves.
    - Under 200 m there is no Save and the reason is shown with the distance in the user's units.
    - The sheet is still open after a rotation. The old dialog and its strings are gone.
  tier2: TrackingViewModelTest and TrackingScreenTest cases for each statement; BackDuringLiveSessionConfirmsTest on the emulator for system Back.

- id: I1
  title: iOS Stop and Back open the stop sheet with Save, Resume and Discard
  branch: feature/tracking-redesign-ios-stop-sheet
  skills: [tm-ios, tm-robustness, tm-testing, design-folder]
  depends_on: [S1]
  gate_with: []
  duties:
    - A repeated tap on Save writes one picture and one activity.
    - A failed save keeps the session.
    - The Live Activity ends once, on Save and on Discard, and stays while the sheet is open.
  allowed_paths:
    - iosApp/Packages/Tracking/Sources/**
    - iosApp/Packages/Tracking/Tests/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
    - config/ui-test-limits.properties
  removes:
    - name: "Stop & Exit"
      kept:
        - design/tracking/spec.md: the design says that this text is removed
        - docs/epics/route-plan-kept-through-tracking.md: the record of a finished epic
  design: design/tracking/spec.md#tracking.stop-sheet, design/tracking/spec.md#tracking.stop-sheet-short, design/tracking/spec.md#tracking.discard-confirm
  ui_risk: every later iOS subtask builds on this sheet
  acceptance:
    - The same statements as A1 on iOS, with the swipe down as a way to close the sheet; there is no rotation case yet.
    - The sheet, the discard question and the error alert are never asked to appear at the same time.
    - IOS_UI_LIMIT is 2100 with the measurement of 2026-12-25 in the file's comment (Q4); nothing else in that file changes.
  tier2: Tracking package tests for each statement; TrackingStopConfirmsUITests for the sheet, Resume, Save and Discard.

- id: A2
  title: Android recording starts when the Tracking screen opens
  branch: feature/tracking-redesign-android-autostart
  skills: [tm-android, tm-robustness, tm-testing, design-folder]
  depends_on: [A1]
  gate_with: []
  duties:
    - The location disclosure still comes before the first system request.
    - Nothing starts while the stored session is read, nor over a session that is held.
    - An Idle Tracking screen whose session was discarded elsewhere is left, not started again.
  allowed_paths:
    - androidApp/feature-tracking/src/**
    - androidApp/app/src/androidTest/**
    - androidApp/app/src/test/**
    - scripts/perf/android-tracking-2h.sh
    - .claude/skills/tm-testing/compose-ui-tests.md
  design: design/tracking/spec.md#tracking.waiting, design/tracking/spec.md#tracking.not-started
  ui_risk: it changes when the permission requests appear
  acceptance:
    - The screen opened from Route records without a tap; D4's cases (restored session, rotation, rebuilt after process death) start nothing.
    - While waiting - zeros, Pause disabled, Stop enabled, the chip "Finding your location…".
    - A refused permission or an unavailable location shows Back, the message and Start, which tries again; Back then leaves without a sheet.
    - Notifications are asked for after the answer about the location (D11).
    - The two-hour measurement script no longer taps the second Start.
  tier2: TrackingViewModelTest, TrackingViewModelRestoreTest and TrackingScreenTest cases; RecreatedTrackingScreenTest for the recreated screen; the emulator
    test ProcessDeathPlanPhase1Test shows that a tap on Route's Start alone records.

- id: I2
  title: iOS recording starts when the Tracking screen opens
  branch: feature/tracking-redesign-ios-autostart
  skills: [tm-ios, tm-robustness, tm-testing, design-folder]
  depends_on: [I1]
  gate_with: []
  duties:
    - Nothing starts while the stored session is read, nor over a session that is held.
    - A screen opened for a restored session that is gone leaves, as today.
  allowed_paths:
    - iosApp/Packages/Tracking/Sources/**
    - iosApp/Packages/Tracking/Tests/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: design/tracking/spec.md#tracking.waiting, design/tracking/spec.md#tracking.not-started
  ui_risk: it changes when the permission requests appear, and ten UI-test classes tap the second Start today
  acceptance:
    - The same statements as A2 on iOS (no rotation or Android process-death case); a view that SwiftUI rebuilds does not start a second session.
    - StartWaitsForRestoreUITests keeps its name and shows that nothing records while the stored session is read.
  tier2: Tracking package tests for each statement; the changed UI tests named under "Existing tests".

- id: A3
  title: The Android notification's Stop pauses, opens the app and shows the stop sheet
  branch: feature/tracking-redesign-android-notification-stop
  skills: [tm-android, tm-kmp-shared, tm-robustness, tm-testing]
  depends_on: [A2]
  gate_with: []
  duties:
    - Only an intent with the notification's own secret is obeyed; the Activity is exported.
    - A recreated Activity does not replay the Stop, and one recreated before it was forwarded does not lose it.
    - A Stop that opens a new process works on the stored session.
  allowed_paths:
    - androidApp/app/src/**
    - androidApp/feature-tracking/src/**
    - data/src/androidMain/**
    - data/src/androidHostTest/**
    - CI_FLAKES.md
    - .claude/skills/tm-android/kotlin-conventions.md
    - .claude/skills/tm-robustness/lifecycle-and-permissions.md
  removes:
    - name: "saved_session_discard_failed"
    - name: "KEY_DISCARD_SESSION_REQUESTED"
    - name: "NotificationStopEndsSessionTest"
      kept:
        - docs/epics/locale-formatted-metrics.md: the record of a finished epic
        - docs/epics/session-ended-by-itself-notification.md: the record of a finished epic
  design: design/tracking/spec.md#tracking.stop-sheet
  ui_risk: it changes what a notification button does and the navigation it causes
  acceptance:
    - From the background, from Route or History and from a killed process, the notification's Stop shows the Tracking screen with the sheet, paused; the session stays stored.
    - Closing the sheet resumes when the session was recording, and leaves it paused when it came from the store.
    - The notification stays while the sheet is open and goes with Save or Discard.
    - Another app's Stop intent changes nothing.
  tier2: TrackingServiceNotificationTest, MainActivityStopIntentTest and SavedSessionOfferViewModelTest cases; on the emulator ExternalStopIntentLeavesSessionTest and
    NotificationStopOpensStopSheetTest (provisional, replaces NotificationStopEndsSessionTest). Human check - a locked real phone (Q2), as the test emulator has no lock.

- id: I3
  title: The Live Activity's Stop pauses, opens the app and shows the stop sheet
  branch: feature/tracking-redesign-ios-live-activity-stop
  skills: [tm-ios, tm-robustness, tm-testing]
  depends_on: [I2]
  gate_with: []
  duties:
    - With no session to stop, Live Activities left over from an ended process are ended.
    - A failed read of the stored session is thrown to the system and loses nothing.
    - The launch's own read of the stored session and the Stop's never both open a Tracking screen.
  allowed_paths:
    - iosApp/Packages/Tracking/Sources/**
    - iosApp/Packages/Tracking/Tests/**
    - iosApp/TrailMetrics/StopTrackingIntent.swift
    - iosApp/TrailMetrics/ContentView.swift
    - iosApp/TrailMetrics/TrailMetricsApp.swift
    - iosApp/TrackingWidget/StopTrackingIntent.swift
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: design/tracking/spec.md#tracking.stop-sheet
  ui_risk: it changes a button the system shows and the app's start
  acceptance:
    - First step, before other work - a trial on the simulator shows how a Live Activity button both runs its intent and opens the app on iOS 26.5, from Apple's
      current documentation. If no supported way does both, the subtask stops ("Re-plan trigger").
    - From the background and from an ended process, Stop shows the Tracking screen with the sheet, paused; the session stays stored and the Live Activity stays.
    - Closing the sheet resumes when the session was recording, and leaves it paused when it came from the store.
  tier2: LiveActivityStopTests; LiveActivityStopUITests for both cases. Human check - a locked real iPhone, as the simulator's lock screen asks for no passcode.

- id: A4
  title: Android Tracking has the new portrait layout
  branch: feature/tracking-redesign-android-layout
  skills: [tm-android, tm-robustness, tm-testing, design-folder]
  depends_on: [A3]
  gate_with: []
  duties:
    - A tick of the time cell recomposes only that cell's card, not the map.
    - The screen may turn off again as soon as Tracking is left.
  allowed_paths:
    - androidApp/feature-tracking/src/**
    - androidApp/core-ui/src/**
    - androidApp/core-ui/README.md
    - androidApp/app/src/test/**
    - androidApp/app/src/androidTest/**
  design: design/tracking/spec.md#tracking.recording-2d, design/tracking/spec.md#tracking.paused, design/tracking/spec.md#tracking.completed
  ui_risk: the camera and landscape subtasks build on this layout
  acceptance:
    - Card, round buttons, chips, controls, messages, margins and the finish card as the spec's Layout and States say; text "Route completed".
    - The location dot is `location` with a white outline; the start pin on Route stays green.
    - No location dot while the session waits for its first fix, nor in `tracking.not-started` (D14).
    - The Google logo is never covered; the map has no zoom buttons and no compass (D9).
    - The screen stays on only while the Tracking screen is shown.
    - At the largest text size the card has two rows of two, buttons stack and the sheets scroll.
  tier2: TrackingScreenTest and TrackingScreenThemeTest cases (positions, colours, both themes, 2x text, the keep-screen-on flag set and cleared).

- id: I4
  title: iOS Tracking has the new portrait layout
  branch: feature/tracking-redesign-ios-layout
  skills: [tm-ios, tm-robustness, tm-testing, design-folder]
  depends_on: [I3]
  gate_with: []
  duties:
    - Back stays reachable with VoiceOver and is found by its label "Back".
    - The screen may turn off again as soon as Tracking is left.
  allowed_paths:
    - iosApp/Packages/Tracking/Sources/**
    - iosApp/Packages/Tracking/Tests/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  removes:
    - name: "Route completed!"
  design: design/tracking/spec.md#tracking.recording-2d, design/tracking/spec.md#tracking.paused, design/tracking/spec.md#tracking.completed
  ui_risk: the camera and landscape subtasks build on this layout
  acceptance:
    - The same statements as A4 on iOS, with 44 pt round buttons, SF Symbols and no navigation bar; the margins are Android's.
  tier2: Tracking package tests (colours, the idle timer set and restored through a fake); UI tests for the layout at the default and the largest text size;
    AccessibilityAuditUITests.

- id: A5
  title: Android follows the location in 2D or 3D, with Re-center
  branch: feature/tracking-redesign-android-camera
  skills: [tm-android, tm-robustness, tm-testing, design-folder]
  depends_on: [A4]
  gate_with: []
  duties:
    - A restored path is shown whole once.
    - A camera move of the app itself is never taken for one by hand.
    - A location update redraws only the last recorded line.
  allowed_paths:
    - androidApp/feature-tracking/src/**
    - androidApp/core-ui/src/**
    - androidApp/app/src/test/**
  design: design/tracking/spec.md#tracking.recording-2d, design/tracking/spec.md#tracking.recording-3d, design/tracking/spec.md#tracking.map-moved
  ui_risk: the landscape subtask builds on this camera
  acceptance:
    - 2D is north up; 3D is tilted about 55 degrees, turned by the heading, with the location in the lower third and an arrow instead of the dot.
    - A pan, rotation or tilt by hand stops the following and shows Re-center; a pinch zoom alone keeps following at the new zoom.
    - The choice is remembered for the next session, and the button names the view it switches to.
    - The saved picture is flat and north up in both views (D10).
  tier2: the camera decisions as pure functions (TrackingScreenStateTest); TrackingScreenTest for the buttons; TrackingScreenSnapshotTest for the picture.
    Human check - how smooth the following is on a real phone, in the owner's ride test.

- id: I5
  title: iOS follows the location in 2D or 3D, with Re-center
  branch: feature/tracking-redesign-ios-camera
  skills: [tm-ios, tm-robustness, tm-testing, design-folder]
  depends_on: [I4]
  gate_with: []
  duties:
    - A restored path is shown whole once.
    - A camera move of the app itself is never taken for one by hand.
    - Reduce Motion still turns camera animations off.
  allowed_paths:
    - iosApp/Packages/Tracking/Sources/**
    - iosApp/Packages/Tracking/Tests/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: design/tracking/spec.md#tracking.recording-2d, design/tracking/spec.md#tracking.recording-3d, design/tracking/spec.md#tracking.map-moved
  ui_risk: the landscape subtask builds on this camera
  acceptance:
    - The same statements as A5 on iOS.
  tier2: TrackingMapPlanTests for the camera decisions; FinishSnapshotCameraTests for the picture; a UI test that pans the map and presses Re-center.
    Human check - as A5.

- id: A6
  title: Android Tracking has the landscape layout
  branch: feature/tracking-redesign-android-landscape
  skills: [tm-android, tm-robustness, tm-testing, design-folder]
  depends_on: [A5]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-tracking/src/**
    - androidApp/core-ui/src/**
    - androidApp/app/src/test/**
  design: design/tracking/spec.md#tracking.recording-2d, design/tracking/spec.md#tracking.stop-sheet, design/tracking/spec.md#tracking.completed
  ui_risk: none
  acceptance:
    - Card, buttons, controls, logo, finish card and sheets as the spec's Landscape paragraph says; nothing is under a camera cutout.
    - Turning the phone keeps the session, the view, an open sheet and a stopped following.
  tier2: TrackingScreenTest cases with a landscape configuration, a cutout and the largest text size.

- id: I6
  title: iOS Tracking turns to landscape, the other screens stay portrait
  branch: feature/tracking-redesign-ios-landscape
  skills: [tm-ios, tm-robustness, tm-testing, design-folder]
  depends_on: [I5]
  gate_with: []
  duties:
    - Every way out of Tracking (Save, Discard, Back, a session that ended elsewhere) brings the app back to portrait.
  allowed_paths:
    - iosApp/Packages/Tracking/Sources/**
    - iosApp/Packages/Tracking/Tests/**
    - iosApp/TrailMetrics/Info.plist
    - iosApp/TrailMetrics/TrailMetricsApp.swift
    - iosApp/TrailMetrics/ContentView.swift
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: design/tracking/spec.md#tracking.recording-2d, design/tracking/spec.md#tracking.stop-sheet, design/tracking/spec.md#tracking.completed
  ui_risk: it changes which directions the whole app allows
  acceptance:
    - The same statements as A6 on iOS, with nothing under the Dynamic Island on either side.
    - No location dot or arrow while the session waits for its first fix, nor in `tracking.not-started` (D14).
    - Route, History, Detail and the app's start stay portrait on an iPhone held sideways.
  tier2: package tests for the rule of allowed directions; UI tests that turn the simulator on Tracking, leave it in landscape, and turn it on Route and History.

- id: S2
  title: Remove what nothing uses any more and bring the documents in line
  branch: chore/tracking-redesign-cleanup
  skills: [tm-kmp-shared, tm-android, tm-ios, tm-testing, tm-robustness]
  depends_on: [A6, I6]
  gate_with: []
  duties: []
  allowed_paths:
    - domain/src/**
    - config/swift-api/**
    - androidApp/app/src/androidTest/**
    - androidApp/feature-tracking/src/**
    - iosApp/Packages/Tracking/Sources/**
    - iosApp/Packages/Tracking/Tests/**
    - iosApp/TrailMetrics/StopTrackingIntent.swift
    - LEARNINGS.md
    - README.md
    - docs/release/ios-app-store.md
    - docs/release/android-play-console.md
    - .claude/skills/tm-android/SKILL.md
    - .claude/skills/tm-ios/SKILL.md
    - .claude/skills/tm-testing/xcuitest-rules.md
  removes:
    - name: "discardLiveOrStored"
      kept:
        - docs/epics/session-ended-by-itself-notification.md: the record of a finished epic
  design: no design (nothing the user sees changes)
  ui_risk: none
  acceptance:
    - Shared functions and controls that no app uses any more are removed with their tests; each removed test is named with the behaviour it covered and where that is covered now.
    - Comments and documents that say Stop discards, that only a finished session is saved or that Start is tapped twice say what the apps do now.
    - tm-android and tm-ios name design/tracking/spec.md as the approved design of Tracking.
  tier2: none — nothing the user sees changes; the existing suites cover it.

- id: S3
  title: Screenshots of every state on both platforms, and the contrast check
  branch: chore/tracking-redesign-screenshots
  skills: [tm-android, tm-ios, tm-testing, design-folder]
  depends_on: [S2]
  gate_with: []
  duties: []
  allowed_paths:
    - androidApp/feature-tracking/src/test/**
    - androidApp/app/src/androidTest/**
    - iosApp/TrailMetricsUITests/**
    - shared-uitest/src/**
  design: no design (it shows the built design, all states)
  ui_risk: none
  acceptance:
    - A picture of each of the ten states per platform, light and dark, portrait and landscape where the spec has both, and the largest text size.
    - The classes run on demand only and are in neither the gate's nor the selection's suites.
    - The contrast of every text and icon colour the screen uses is measured and listed; a value under its minimum is reported, not changed.
  tier2: none — the pictures are for the designer's and the owner's look.
```

## Waves

- Wave 1: S1
- Wave 2: A1 ∥ I1   (disjoint: Android paths and iOS paths; the same holds for waves 3 to 7)
- Wave 3: A2 ∥ I2
- Wave 4: A3 ∥ I3
- Wave 5: A4 ∥ I4
- Wave 6: A5 ∥ I5
- Wave 7: A6 ∥ I6
- Wave 8: S2
- Wave 9: S3

If Q3 is answered yes: after wave 6 the run stops, puts screenshots of the main states of both apps on the integration branch, and waits for the owner's "go on".

## Edge cases per platform

### tracking

| Edge case | android | ios |
|---|---|---|
| Large text: the metrics card breaks into two rows of two | A4, A6 | I4, I6 |
| Location permission removed while recording | A2 | I2 |
| Dark theme: the dark map style | A4, A5 | I4, I5 |

"Unchanged from today" for the removed permission: A2 and I2 show with a test that it stays so.

## Responsibilities moved

- **Responsibility:** "Stop was pressed and is not answered yet" (old owner: the visibility of a dialog in each screen; new owner: `TrackingSessionManager`, subtask S1, used by A1, I1, A3, I3)
- **1. Lifetime.** The manager lives as long as the process, the dialog as long as the screen. Resume, close, Save and Discard clear the request -> the manager -> S1's cases. A new session starts without one -> `start` -> an S1 case. Process death: not stored, the session comes back Paused -> an S1 case of restore.
- **2. Ordering and timing.** The dialog did not pause; the request pauses first and then opens the sheet -> the manager -> an S1 case. A route end cannot arrive while the sheet is open, because a paused session takes no fixes -> an S1 case.
- **3. External resources.** Location updates stop at the request and start again on Resume or close -> `pause` and `resume` of the manager -> S1's cases with the fake repository. The Android service and its notification stay while paused, as today -> A3 on the emulator. The Live Activity stays and shows paused -> I3.
- **4. Threads and contexts.** The Live Activity's intent runs on the main actor and calls a suspending function that reads the store on its own dispatcher, as today -> S1, I3.
- **5. Exit paths.** Save, Discard and a failed save: the first two leave Idle with nothing stored; a failed save leaves Paused, stored, with the sheet still open -> A1, I1.

- **Responsibility:** starting the recording (old owner: the tap on the second Start; new owner: the opening of the screen, subtasks A2, I2)
- **1. Lifetime.** A screen can be built more than once per opening. The mark "already started" is kept in the saved state on Android and in the ViewModel on iOS -> A2, I2.
- **2. Ordering and timing.** The tap came after the stored session was read and after the user had seen the screen. Now the start waits for the read -> the ViewModels -> TrackingViewModelRestoreTest, StartWaitsForRestoreUITests.
- **3. External resources.** Android starts its foreground service only from a visible app: the start runs while the screen is started, after the permission answer -> A2, on the emulator.
- **4. Threads and contexts.** Unchanged: the main thread calls `start`, as the tap did -> no test needed beyond the ones above.
- **5. Exit paths.** Permission refused or no location: no session, nothing stored, `tracking.not-started` -> A2, I2.

- **Responsibility:** ending a session from outside the app (old owner: a discard that ran without a screen; new owner: the sheet, subtasks A3, I3)
- **1. Lifetime.** The discard ran in the application scope so that it survived a closed Activity. A pause is one quick state change and is stored by the manager's own collector -> A3's killed-process case.
- **2. Ordering and timing.** On iOS the launch's read of the stored session and the Stop's read can overlap: both go through the store's lock -> S1, I3. open risk: which of the two opens the Tracking screen first; I3 has to show that only one does.
- **3. External resources.** The discard ended the notification and every Live Activity. Now only Save and Discard in the sheet do -> A3, I3.
- **4. Threads and contexts.** open risk: how iOS 26.5 runs the intent and opens the app from an ended process; I3's first step measures it.
- **5. Exit paths.** Nothing to stop: Android opens the app on Route, iOS ends leftover Live Activities -> A3, I3.

## Existing tests that pin behavior the epic removes

Found on 2026-12-25 by two read-only sweeps, by what the tests assert and then by the callers of each shared helper. The bodies of the UI tests, the robots and the
fixtures were read; most ViewModel tests were judged by name and by the line that calls Start or Stop. A worker that finds one more under these headings treats it like its neighbours and names it.

**Android**, folder `androidApp/feature-tracking/src/test` unless named:

| Tests | Assert today | What happens |
|---|---|---|
| `TrackingScreenTest`: every case on Stop, Back and the exit dialog, from "Stop while tracking shows the exit dialog and does not navigate" to "confirming the exit dialog discards the session and navigates back once" | a dialog opens, the session goes on, confirming discards | A1: the sheet, paused; the two confirm-discards cases become Discard in the sheet |
| `TrackingViewModelTest`: "Stop while tracking discards the session and stops the tracking service", "Stop while paused discards the session", "finish before the session is finished saves nothing and does not signal" | Stop discards; only Finished saves | A1: Stop asks; Paused saves from 200 m |
| `TrackingViewModelStoredSessionTest`: "Stop discards the session and clears the stored one" | Stop discards | A1: Discard in the sheet does |
| `TrackingViewModelDiscardFinishedTest`: "Discard is offered for a finished session only", "a discarded finished session becomes Idle, its stored copy is cleared and Start is offered", "Start after a discard begins a new session", "DiscardFinished does nothing while tracking or paused" | Discard only for Finished; Start afterwards | A1 and A2: Paused too; no Start offered |
| `TrackingScreenTest`: "Idle shows only Start and no metrics"; the cases on Start and the location permission, from "Start with the location permission granted starts a session" to "denying the requested location permission does not start"; "Start can be tapped while the error of a failed profile read is shown"; "a restored finished session can be discarded and a new one started" | the second Start | A2: starts on open; Start only in not-started |
| `TrackingViewModelTest`: "initial state is Idle with no calories and only start enabled", "start transitions to Tracking at the start point and starts the tracking service", "granting location permission starts tracking at the given point", "granting location permission records the wall-clock start time"; `TrackingViewModelRestoreTest`: "before the stored session is loaded Start is not possible and a Start action starts nothing", "with nothing stored Start becomes possible and starts a session", "after Stop discarded the session a new ViewModel over the same manager shows Start", "after the route's end and a saved Finish a new ViewModel over the same manager shows Start", "Finish with a failing clear still sends Saved and a new ViewModel over the same manager offers Start" | Start from Idle | A2: as above |
| `TrackingScreenThemeTest`: the case on the dot's colour | the primary green | A4: `location` |
| `TrackingScreenStateTest`: the camera cases, from "camera does nothing for an empty path" to "camera follows the last point once a path was seen, so a live session is never fitted" | always follows | A5: kept, with the map-moved and 3D cases added |
| domain `TrackingControlsTest` | Stop is the discard control | S1 adds cases; S2 changes what is removed |
| data `TrackingServiceAndroidHostTest`: "the Stop action opens the app with the authorized stop action, the body with the open action"; app `TrackingServiceNotificationTest`: "the Stop button still carries the Stop action and the secret", `MainActivityStopIntentTest`, `SavedSessionOfferViewModelTest`, `SavedSessionOfferEventsTest` | the notification's Stop discards | A3: it pauses and asks; the secret's cases stay |
| androidTest `NotificationStopEndsSessionTest` | the session ends | A3: replaced, see A3 |
| androidTest `ProcessDeathPlanPhase1Test` and `ProcessDeathPlanPhase2Test` | phase 1 sees the second Start; phase 2 finds Route with its plan after the process died | A2: phase 1 sees Pause, then discards the session, which would otherwise be offered in place of Route in phase 2; what phase 2 proves (the plan survives) stays |
| androidTest `BackDuringLiveSessionConfirmsTest` | the dialog's title and Cancel | A1: the sheet; name kept |

Helpers whose callers change with them: `TrackingScreenRobot` (`clickStart`, `clickStop`, `confirmExit`, `dismissExit`, `assertIdleControls`, the exit-dialog assertions),
`showStartedSession` and `showReachedDestination` in `TrackingScreenTest` and `TrackingScreenSnapshotTest`, and `LiveSessionRule` (starts through the manager, so it stays).

**iOS**, folder `iosApp/Packages/Tracking/Tests/TrackingTests` unless named:

| Tests | Assert today | What happens |
|---|---|---|
| UI `TrackingStopConfirmsUITests` (3 tests) | the alert, Cancel, "Stop & Exit" discards | I1: the sheet, close, Resume, Save, Discard; class name kept |
| `TrackingViewModelTests`: `test_onStopClicked_fromTracking_isFinishedSynchronouslyAndStopsService`, `test_onStopClicked_fromPaused_isFinished`, `test_calories_afterStop_stayForTheFinishedSession`; `TrackingViewModelLiveActivityTests`: `test_onStopClicked_endsWithTheTimeUpToTheStopAndNoSpeed`, `test_onStopClicked_endsTheLiveActivityOnce`; `TrackingViewModelControlsTests`: `test_controls_areExactlyWhatDomainSaysInEveryState`, `test_controls_whileRestoring_offerNoStartAndTheRestAsDomainSays`; `TrackingViewModelDiscardFinishedTests`: `test_canDiscardFinished_isOfferedForAFinishedSessionOnly`, `test_canDiscardFinished_isFalseWhileTheScreenLeavesThroughStop`; `TrackingViewModelFinishTests`: `test_onFinishClicked_whileProfileIsLoading_doesNothingAndLaterFinishSaves`; `TrackingViewModelSaveFailureTests`: `test_finishBeforeTheWarningWasShown_offersNoWarningToTheNextStream`; `TrackingViewModelClearSessionTests`: `test_onStopClicked_atTheRouteEnd_keepsTheStoredSessionForFinish`; `SessionEndedNotifierTests`: `test_stop_postsNothing` | Stop finishes the session at once | I1: Stop asks; the Live Activity ends on Save or Discard |
| `TrackingViewModelTests`: `test_init_isIdleAndOnlyStartIsAvailable` and the `test_onStartClicked_...` cases; `TrackingViewModelPlannedRouteTests`: `test_onStartClicked_keepsThePlannedRouteInTheSessionDetails`, `test_onStartClicked_storesThePlannedRouteWithTheSession`; `TrackingViewModelNotificationTests`: `test_plannedStart_requestsAuthorizationOnce`, `test_plannedStart_afterTheUserDecided_doesNotAskAgain`, `test_planlessStart_doesNotRequestAuthorization`; `OfferedSessionDiscardOrderTests`: `test_aScreenOpenedWithStart_staysIdleAndStarts`; `SavedSessionOfferTests`: `test_restoreOnce_whileTheStoreLoadIsHeld_startIsNotOfferedAndDoesNothing`, `test_restoreOnce_withNothingStored_startIsAvailableOnceTheReadReturns` | Start is tapped | I2: starts on open |
| UI `StartWaitsForRestoreUITests`, `RoutePlanRelaunchUITests`, `HistoryScreensUITests` (repeat a route), `RouteStartWithoutRouteUITests`, `SessionEndedNotificationUITests`, `FinishedSessionDiscardUITests`, `TrackingFinishTwiceUITests`, `TrackingSessionNotSavedUITests`, `TrackingSessionNotSavedWithErrorUITests`, `LaunchPerformanceTests` (tracking session) | tap or wait for the second Start | I2: that goes, the rest stays (the session store of `RoutePlanRelaunchUITests` is in memory, so its relaunch still shows Route) |
| `LiveActivityStopTests` (5 tests), UI `LiveActivityStopUITests` (2 tests) | Stop discards and ends the Live Activity | I3: it pauses, opens the sheet, keeps both |
| `OfferedSessionDiscardOrderTests`, `TrackingViewModelDiscardElsewhereTests` (the rest) | a session discarded from the lock screen | I3 changes them; S2 removes what can no longer happen |
| `TrackingMapColorsTests`: `test_colors_areTheRolesOfTheirTheme`, `test_locationDot_isDrawnInTheThemesColorWithAWhiteOutline` | the dot is primary | I4: `location` |
| `LocalizationTests` | the text "Route completed!" | I4: "Route completed" |
| UI `AverageSpeedUITests`, `ElapsedTimeTicksUITests`, `MetricsFollowTheLocaleUITests` | a metric cell by its label | I4: kept; the cell stays one element with the same label and value |
| `TrackingMapPlanTests`: `test_cameraPlan_liveSessionStartingWithOnePoint_followsTheLastPoint`, `test_cameraPlan_everyLaterChangeOfALiveSession_followsTheLastPoint` | always follows | I5: kept for following, cases added |

Helpers: `makeFinishedSubject` in `TrackingTestCase` (Start, then Stop; callers in the clear-session, finish, pending-events and view-model tests) and `trackingStartButton` in the UI tests
(kept for the not-started state; its callers above stop using it).

D5 also changes tests that count the time from Start: S1 names each in its hand-back; its paths hold the test folders of both apps.

## Subtasks with an interim state

none: S1 only adds, so the old screens keep working until each pair replaces them. Between waves 2 and 4 the notification's and the Live Activity's Stop still discard; that state is only on the integration branch.

## New permanent gate steps

none: no subtask adds a permanent gate step. The UI suites grow; each gate's log gives the iOS suite's time, and a run above 80 % of the new limit (1680 s) is reported to the owner.

## Acceptance coverage

| Goal criterion | Subtask | Check that proves it |
|---|---|---|
| Recording starts when the screen opens | A2, I2 | TrackingViewModelTest, TrackingViewModelTests, the changed UI tests |
| One sheet for Stop and Back | S1, A1, I1 | TrackingScreenTest, TrackingStopConfirmsUITests |
| The same sheet from the notification and the Live Activity | S1, A3, I3 | NotificationStopOpensStopSheetTest (provisional), LiveActivityStopUITests |
| 200 m, or a completed route at any distance | S1, A1, I1 | TrackingControlsTest, TrackingViewModelTest, TrackingViewModelFinishTests |
| 2D, 3D, Re-center | S1, A5, I5 | the camera plan tests of both apps, the owner's ride test |
| Blue location, compact metrics, screen stays on | A4, I4 | TrackingScreenThemeTest, TrackingMapColorsTests, the layout tests |
| Landscape, other iOS screens portrait | A6, I6 | landscape cases of TrackingScreenTest, the UI tests of I6 |

## Re-plan trigger

- I3's first step finds no supported way to run the intent and open the app: the owner decides between a button that opens the app and pauses there, and keeping an intent that only pauses.
- iOS does not keep the other screens portrait while Tracking may turn (an iPad in a window is a likely case, as the app also runs on iPad): the owner decides what holds there.
- A subtask needs a protected path or a new dependency.

## Epic-level Tier 2

- Both full UI suites on the integrated branch, in the epic's final gate.
- `scripts/perf/measure-scope.sh` on the whole branch, and the comparisons it names.
- The owner's checks on a real Android phone and a real iPhone: Stop from a locked phone on both; the dark map; nothing under the camera cutout or the Dynamic Island in landscape.
- Final smoke check: open Tracking from Route, record over 200 m, switch to 3D, turn the phone, press Stop, save, and find the activity with its picture in History.

## After the epic

- The owner's ride test of 2D against 3D (battery and smoothness) is recorded in the roadmap, as P5 asks. It needs the merged app, so it is no condition of the epic PR.
- When it is done and the full UI run of `main` on the merge commit is green, a small PR ticks P5 and deletes the record `tracking-redesign`.
