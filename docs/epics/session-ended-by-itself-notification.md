# Epic: A notification when a session ends by itself

- **Slug:** session-ended-by-itself-notification
- **Integration branch:** feature/epic/session-ended-by-itself-notification
- **Goal:** When `TrackingSessionManager` ends a session by itself at the end of the planned route (also with the phone locked), the user
  gets a notification on Android and on iOS. Tapping it opens the app on the finished session's Finish card, from a running app and
  after the process has died. The notification never appears for a session the user ended (Stop, Discard, the Live Activity's Stop,
  the Android notification's Stop). Both platforms take it from one domain event. In the same epic, the Android foreground tracking
  notification gets a space between its words and the distance, and shows the elapsed time (board record
  `android-tracking-notification-content`).
- **Out of scope:** a notification for any other end (a location failure, a save failure, process death); a pre-prompt or
  rationale screen for the notification permission on either platform, and the Android denial handling (record
  `android-location-permission-denial-and-disclosure` keeps it); push notifications, a server or any entitlement; a discard control
  for a finished session (record `finished-session-discard-control`); a change to when the manager ends a session (thresholds,
  restored sessions: the route-completion epic's decisions 3 and 4); the iOS Live Activity's content; localization beyond the
  English source strings; any change to `BOARD.md` by a subtask (the orchestrator's board commit does that).
- **Approved by:** the owner, 2026-12-01: D1 to D9 as written, with two changes asked in the review of #468 and made in this
  plan: the notification permission's system alert is kept out of the iOS UI tests (D4, S4, S5), and S2 is a `feature/` branch
  (it adds the elapsed time, D8). The owner still merges the PR that adds this plan (`/docs/epics/` is a protected path).
- **Status:** plan, approved 2026-12-01. The orchestrator's board commit at the end of the run sets this line to `done`.
- **Source:** BOARD.md records `session-ended-by-itself-notification` (Order 62; its Done when asks for "a short design the owner
  approves": this plan is that design) and `android-tracking-notification-content` (Order 190; it changes the same Android
  notification code, so it rides in this epic).

## Why an epic

It spans `domain`, `data`'s Android code and `iosApp`, and `main` should not hold an event that only one platform shows, or a
notification on one platform only (`epic-orchestration`, "Epic or single task?"). After the contract subtask (S1), the Android and iOS work
have disjoint paths and run in parallel.

## What the code does today (read on 2026-12-01, `main` at 42a873a6)

- The manager ends a session by itself in one place: `observeLocation`, `if (completion.reachedNow) stop()`
  (`TrackingSessionManager.observeLocation`). `stop()` is also the user's Stop; `discard()` calls `stop()` and then
  `clearSession()`; the Live Activity's Stop calls `discardLiveOrStored()`, which never passes through `Finished`. Every non-Idle state is
  saved to the Room store, and `restore()` keeps a `Finished` session `Finished`, so a finished session survives process death.
- The only one-shot flow of the manager, `locationIssues`, is a `MutableSharedFlow(extraBufferCapacity = 1)` with no replay: an emission
  with no collector is lost (`tm-kmp-shared`, "Events that must not be silently dropped").
- 24 files construct `TrackingSessionManager` (Android tests, `domain` tests, `shared-uitest`, the Swift `TrackingSubject`). A new
  constructor parameter would touch all of them; a new property does not.
- **Android:** `TrackingService` (`data/src/androidMain/.../data/tracking/TrackingService.kt`) is the foreground service; channel
  `tracking_channel` ("Tracking", `IMPORTANCE_LOW`), notification ids 1 (foreground) and 2 (the restart notice, `RestoredNotification.kt`,
  same channel). It collects only `currentState`, on `lifecycleScope`. At the route's end `stop()` stops the service and its notification
  goes away; nothing else is posted. The body's tap opens `MainActivity` with `ACTION_OPEN_TRACKING`, and `SavedSessionOfferViewModel`
  offers the current session, `Finished` included, which shows the Finish card (the `canSave` branch of `TrackingScreen`). `POST_NOTIFICATIONS` is
  asked on every entry to the Tracking screen with the result ignored (a known deviation, `tm-robustness`). `minSdk` 26, `targetSdk` 37.
- **Android text (record 190):** `TrackingNotificationText.kt` builds "Tracking...%1$s" and "Paused - %1$s" from `data`'s
  `strings.xml`, so the owner saw "Tracking...358 m". No elapsed time, no `setWhen`, no chronometer. The iOS Live Activity shows distance
  and an elapsed timer drawn by the system (`TrackingLiveActivity.swift`, `ElapsedTimerText`).
- **iOS:** no `UserNotifications` code anywhere; one app delegate (`TrailMetricsAppDelegate`, only `applicationWillTerminate`). The Live
  Activity controller and `TrackingViewModel` are per screen; nothing app-wide observes the manager. Koin starts in `TrailMetricsApp.init`,
  which already builds the manager (`StopTrackingIntent.trackingSessionManager`). The Finish card is `TrackingView.finishCard`, shown while
  `canFinish`; `SavedSessionOfferModel` offers a stored `Finished` session after a relaunch. `LiveActivityLink` opens the Tracking tab
  only for `tracking`/`paused`. New `.swift` files under `iosApp/TrailMetrics/` join the target with no `project.pbxproj` edit (synchronized
  group). Info.plist has `UIBackgroundModes = [location]`.
- **The record's iOS "permission text with its purpose string" does not exist as such:** iOS has no Info.plist purpose string for local
  notifications; the system dialog's text is fixed. The permission text the owner decides is therefore only *when* the app asks (D4). A local
  notification collects and sends no data, so the App Privacy label and `PrivacyInfo.xcprivacy` do not change (D9).

## Decisions for the owner (the design)

Each has the agent's recommendation. The owner approves the plan with these as written, or writes the change next to the number.

- **D1. The event.** `TrackingSessionManager` gets `val sessionsEndedByItself: Flow<SessionEndedByItself>`, with
  `data class SessionEndedByItself(val distanceMeters: Double, val elapsedMillis: Long)` in `domain/model` (names provisional). It is
  backed by a `Channel(Channel.BUFFERED)` exposed with `receiveAsFlow()`: an event that ends a session with nobody collecting is kept
  until a collector comes, in this process (the delivery choice `tm-kmp-shared` asks for; a `SharedFlow` like `locationIssues` would drop
  it when the phone is locked and no screen collects). It is emitted only by the route-end branch, after `stop()` has made the state
  `Finished`, with that state's distance and elapsed time, with `trySend` (the call runs in the collector whose job `stop()` has just
  cancelled, so it must not suspend). Never on `stop()`, `discard()`, `discardLiveOrStored()`, `clearSession()` or `restore()`. A
  `Channel` hands each event to one collector: each platform has exactly one (D3, D5). *Recommended:* as written. Rejected: a
  constructor port like `TrackingServiceLauncher` (24 files change, and the iOS strings would have to come through Kotlin); a `StateFlow`
  (a restored `Finished` session would look like a new end).
- **D2. Wording** (English source; `data`'s `strings.xml` on Android, the Tracking package's String Catalog on iOS). Title
  "Route completed". Body "%1$s in %2$s. Tap to save it." (distance from `formatDistance`, time from `formatElapsedTime`, as the screens show
  them), for example "5.21 km in 42:10. Tap to save it." Same on both platforms. *Recommended:* as written.
- **D3. Android channel and posting.** A new channel `session_end_channel`, name "Finished sessions", `IMPORTANCE_DEFAULT` (it sounds and
  shows on the lock screen, no heads-up pop-up; the user can change it in the system settings), notification id 3, auto-cancel on tap. The
  tap is the same `ACTION_OPEN_TRACKING` intent the foreground notification's body uses (its own request code), so the existing
  `SavedSessionOfferViewModel` path opens the Finish card. The collector is a Koin single in `data`'s Android tracking module with its own
  app-lifetime scope on `Dispatchers.Default`, holding the application `Context` only; `TrackingService` starts it (idempotently) once it has
  the manager, so it is collecting before any session can end, without building the manager on the main thread at app start (the
  `OffMainLazy` rule). Not the service's `lifecycleScope`: the service is destroyed at the very moment of the event (the route-completion
  epic's decision 8). The permission needs nothing new: `POST_NOTIFICATIONS` is already asked; denied means no notification, and the Finish
  card is still there on return. *Recommended:* as written.
- **D4. iOS permission: when to ask.** `UNUserNotificationCenter.requestAuthorization(options: [.alert, .sound])` when the user starts a
  session on a planned route (the only session that can end by itself), at most once per install (the system shows its dialog once anyway),
  never at launch. No pre-prompt screen. Denied: no notification, nothing else changes. *Recommended:* as written. Alternative: ask at
  launch (simpler, but out of context, and Apple's guidance is to ask in context).
  **UI tests (the owner's change of 2026-12-01).** The UI tests launch the app with fakes behind Koin, but `UNUserNotificationCenter` is
  the system's, so a real request at a planned start would put a system alert over every UI test that starts a planned session. The
  request and the posting therefore reach the system only through one protocol, `NotificationCenterClient` (S4), and the app chooses
  the client once, at launch (S5): the real one in a normal launch; under `#if UITEST_SEAM` with a `-uiTestScenario`, a fake client
  that never calls the system (it records the request, reports "not determined" and posts nothing), for every scenario except the one
  scenario of this epic that needs the real notification (S5's `RouteEndReached`). That one UI test answers the alert itself, through
  SpringBoard (a helper in S5's own UI test file, on the pattern of the `Springboard` type in `LiveActivityStopUITests`, which does
  not change), only when it appears: a simulator that has already
  granted it shows none. No existing UI test changes.
- **D5. iOS posting and tap.** An app-scope Swift collector (a class in the Tracking package, started once from `TrailMetricsApp` after
  Koin starts) posts a local notification with no trigger (at once) and identifier `session-ended-by-itself`, inside a
  `beginBackgroundTask` so a locked app that has just lost its location updates is not suspended before the post. `TrailMetricsAppDelegate`
  becomes the `UNUserNotificationCenterDelegate` (set in `didFinishLaunching`); a tap selects the Route tab and opens the Tracking screen for
  the current session, which shows the Finish card; after a cold launch it goes through the same restore as `SavedSessionOfferModel`.
  *Recommended:* as written.
- **D6. App in the foreground.** The notification is posted anyway, on both platforms (on iOS `willPresent` returns `.banner`, `.list`,
  `.sound`). The Finish card on screen already says it, so this is a duplicate when the user is looking, but it makes both platforms behave
  the same and needs no foreground detection on Android (which would need `lifecycle-process`, a dependency no task names).
  *Recommended:* as written. Alternative: on iOS present nothing in the foreground (`[]`), and accept that the platforms differ.
- **D7. The notification goes away with the session.** When the state leaves `Finished` (Finish saves it, the user discards it, a new
  session starts), the collector removes the notification (Android `cancel(3)`, iOS `removeDeliveredNotifications`). A notification left
  from a process that died and a session cleared in a later process without the collector running stays until tapped or swiped; its tap then
  opens the app with no session to offer (the existing behavior of `ACTION_OPEN_TRACKING` with no session; on iOS the Route tab). Open risk,
  accepted: rare, and nothing is lost. *Recommended:* as written.
- **D8. Record 190: the foreground notification's content.** Keep the title "TrailMetrics" and the "Setting up..." text. While tracking:
  "Tracking · %1$s" (distance) with the system chronometer for the elapsed time (`setUsesChronometer(true)`, `setShowWhen(true)`,
  `setWhen(now − elapsed)`, so it advances with no extra `notify()`), which matches the iOS Live Activity's system-drawn timer. While paused:
  "Paused · %1$s · %2$s" (distance, `formatElapsedTime`) and no chronometer (a chronometer cannot be stopped). No speed, pace or calories:
  the notification is a glance, and the speed of a single fix changes every second, which a chronometer-free text could not show without a
  `notify()` per second. The string keys stay; their values change. *Recommended:* show elapsed time, as written. Alternative: only the space
  fix, and record in `tm-android` that the notification shows distance only.
  **Fallback (the owner's decision of 2026-12-01, after S2's first gate):** with the chronometer the notification's Stop action did not
  appear in the shade (`NotificationStopEndsSessionTest`). S2 first finds the cause by measurement and keeps the chronometer; if the cause
  is not found within the workflow's fix attempts, S2 shows the elapsed time as plain text updated with each re-post instead
  ("Tracking · %1$s · %2$s", no chronometer), without stopping.
- **D9. iOS privacy and release.** No change to `Info.plist`, `PrivacyInfo.xcprivacy` or the App Privacy answers (local notifications
  collect nothing; no push entitlement). For `ios-release-readiness` (7, review notes) the run record notes that the app posts a local
  notification at the route's end; record 62's Done when asks for "the permission text in the iOS privacy and App Privacy answers": by D4 and
  this point there is none, which the epic PR says. *Recommended:* as written.

## Subtasks

```yaml
- id: S1
  title: Emit one domain event when the manager ends a session by itself
  branch: feature/session-ended-by-itself-notification-domain
  skills: [tm-kmp-shared, tm-robustness, tm-testing]
  depends_on: []
  gate_with: []
  duties:
    - emitted after the state is Finished, with that state's metrics, by a non-suspending send in a collector that stop() has cancelled
    - never emitted by stop(), discard(), discardLiveOrStored(), clearSession() or restore()
    - an event with no collector is kept until one collects (no loss in-process)
  allowed_paths:
    - domain/src/commonMain/kotlin/dev/roozbahani/trailmetrics/domain/tracking/TrackingSessionManager.kt
    - domain/src/commonMain/kotlin/dev/roozbahani/trailmetrics/domain/model/SessionEndedByItself.kt
    - domain/src/commonTest/kotlin/dev/roozbahani/trailmetrics/domain/tracking/TrackingSessionManagerSessionEndedByItselfTest.kt
    - domain/README.md
  acceptance:
    - D1 as approved; no constructor change of TrackingSessionManager; no data, shared or core file changes.
    - kotlin.test cases (provisional names) in TrackingSessionManagerSessionEndedByItselfTest - `the route's end emits one event with the
      finished distance and time`; `the event waits for a collector that starts after the end`; `stop emits nothing`; `discard of a running
      session emits nothing`; `discardLiveOrStored emits nothing`; `a plan-less session never emits`; `a restored finished session emits
      nothing`; `later fixes after the end emit nothing more`; `a second planned session emits its own event`.
    - The KDoc of the new property states its delivery (buffered, one collector) as tm-kmp-shared asks.
  tier2: none — no user-visible change until S3 and S4; the event is covered by the kotlin.test cases above (run on the Android host and the
    iOS simulator by allTests).

- id: S2
  title: Android foreground notification - a space before the distance and the elapsed time (record 190)
  # feature/, not bugfix/: the elapsed time (D8) is new functionality; the missing space is fixed in the same branch
  # (tm-pr-workflow, "Branching": one type per branch, the closest one)
  branch: feature/session-ended-by-itself-notification-foreground-content
  skills: [tm-kmp-shared, tm-robustness, tm-testing]
  depends_on: []
  gate_with: []
  duties: []
  allowed_paths:
    - data/src/androidMain/kotlin/dev/roozbahani/trailmetrics/data/tracking/TrackingNotificationText.kt
    - data/src/androidMain/kotlin/dev/roozbahani/trailmetrics/data/tracking/TrackingService.kt
    - data/src/androidMain/res/values/strings.xml
    - data/src/androidHostTest/kotlin/dev/roozbahani/trailmetrics/data/tracking/TrackingNotificationTextAndroidHostTest.kt
    - androidApp/app/src/test/kotlin/dev/roozbahani/trailmetrics/TrackingServiceNotificationTest.kt
    - androidApp/app/src/androidTest/kotlin/dev/roozbahani/trailmetrics/NotificationBodyOpensTrackingTest.kt
  acceptance:
    - D8 as approved. The tracking text has a separator with spaces ("Tracking · 358 m"); paused shows distance and elapsed time.
    - TrackingNotificationTextAndroidHostTest asserts the new Tracking and Paused texts (the old asserts of "Tracking...1.23 km" and
      "Paused - 850 m" change, see "Existing tests").
    - TrackingServiceNotificationTest (Robolectric) gains `tracking state uses the chronometer from the elapsed time` and `paused state has
      no chronometer` (provisional), reading the posted notification's `when` and `showChronometer` extras.
    - The elapsed time for setWhen is computed from TrackingMetrics.elapsedMillis plus the time since lastUpdateElapsedRealtimeMillis, so a
      notification re-posted at each fix does not jump.
  tier2: TrackingNotificationTextAndroidHostTest and the two TrackingServiceNotificationTest cases. Human check (no test reads the system's
    drawing of a chronometer): in the epic's final smoke check, the shade shows "Tracking · <distance>" with a running timer, and "Paused ·
    <distance> · <time>" with no running timer after Pause.

- id: S3
  title: Android - post the session-ended notification from the event
  branch: feature/session-ended-by-itself-notification-android
  skills: [tm-kmp-shared, tm-android, tm-robustness, tm-testing]
  depends_on: [S1, S2]
  gate_with: []
  duties:
    - the collector outlives TrackingService (app-lifetime scope, not lifecycleScope) and holds only the application Context
    - started before any session can end, idempotently, without building the manager on the main thread
    - the notification is removed when the state leaves Finished (save, discard, new session)
    - notify() and cancel() off the main thread; no notify() after the cancel for the same session
  allowed_paths:
    - data/src/androidMain/kotlin/dev/roozbahani/trailmetrics/data/tracking/SessionEndedNotifier.kt
    - data/src/androidMain/kotlin/dev/roozbahani/trailmetrics/data/tracking/TrackingService.kt
    - data/src/androidMain/kotlin/dev/roozbahani/trailmetrics/data/tracking/OpenTrackingIntent.kt
    - data/src/androidMain/kotlin/dev/roozbahani/trailmetrics/data/di/AndroidTrackingModule.kt
    - data/src/androidMain/res/values/strings.xml
    - data/src/androidHostTest/kotlin/dev/roozbahani/trailmetrics/data/tracking/SessionEndedNotifierAndroidHostTest.kt
    - androidApp/app/src/test/kotlin/dev/roozbahani/trailmetrics/SessionEndedNotificationTest.kt
    - androidApp/app/src/androidTest/kotlin/dev/roozbahani/trailmetrics/SessionEndedNotificationOpensFinishCardTest.kt
    - shared/src/androidHostTest/kotlin/dev/roozbahani/trailmetrics/shared/di/KoinGraphAndroidTest.kt
  acceptance:
    - D2, D3, D6 and D7 as approved for Android. The open-tracking PendingIntent builder moves out of TrackingService (OpenTrackingIntent.kt)
      and both notifications use it with their own request codes.
    - Robolectric tests (provisional names) - `the route's end posts one notification on the finished-sessions channel`; `its text has the
      distance and the time`; `its tap opens tracking` (ACTION_OPEN_TRACKING); `stop posts nothing`; `discard posts nothing`; `finishing the
      session removes it`; `a new session removes it`; `starting the notifier twice collects once`.
    - An instrumented test (provisional `SessionEndedNotificationOpensFinishCardTest`, the pattern of NotificationBodyOpensTrackingTest) - a
      planned session driven to the route's end posts the notification (read from NotificationManager's active notifications), and its
      content intent opens the Tracking screen with the Finish card.
    - No new dependency, no manifest change.
  tier2: The Robolectric tests and SessionEndedNotificationOpensFinishCardTest above. Human check (a locked device and the real system
    shade are what no test drives): the epic's locked-device check on Android.

- id: S4
  title: iOS - post the session-ended notification from the event, and ask the permission
  branch: feature/session-ended-by-itself-notification-ios-package
  skills: [tm-ios, tm-robustness, tm-testing]
  depends_on: [S1]
  gate_with: [S5]   # S4 alone sends the real authorization request from the app, an alert in the planned-route UI tests until S5 gives them the fake client
  duties:
    - the collector is app-scoped (not per screen), one per process, and posts inside a background task
    - authorization is asked at the start of a planned session only, never at launch
    - the delivered notification is removed when the state leaves Finished
  allowed_paths:
    - iosApp/Packages/Tracking/Sources/Tracking/SessionEndedNotifier.swift
    - iosApp/Packages/Tracking/Sources/Tracking/NotificationCenterClient.swift
    - iosApp/Packages/Tracking/Sources/Tracking/TrackingViewModel.swift
    - iosApp/Packages/Tracking/Sources/Tracking/TrackingView.swift
    - iosApp/Packages/Tracking/Sources/Tracking/Localizable.xcstrings
    - iosApp/Packages/Tracking/Tests/TrackingTests/**
  acceptance:
    - D2, D4, D6 and D7 as approved for iOS. UNUserNotificationCenter is reached only through a small protocol (NotificationCenterClient):
      the package's tests use a hand-written fake, and the app chooses the client (D4, "UI tests"; S5). SessionEndedNotifier,
      TrackingViewModel and TrackingView (which builds the view model) take the client as a parameter whose default is the real one, so no existing call site or test changes; nothing in
      the package calls UNUserNotificationCenter.current() outside the real client.
    - Swift tests (provisional names) - `test_routeEnd_postsOneNotificationWithDistanceAndTime`; `test_stop_postsNothing`;
      `test_discard_postsNothing`; `test_leavingFinished_removesTheNotification`; `test_plannedStart_requestsAuthorizationOnce`;
      `test_planlessStart_doesNotRequestAuthorization`; `test_denied_postsNothingAndThrowsNothing`.
    - No pbxproj, Info.plist or PrivacyInfo change.
  tier2: The Swift tests above. Human check: the epic's locked-device check on iOS (S5 wires the collector into the app).

- id: S5
  title: iOS - start the collector at launch and open the Finish card from a tap
  branch: feature/session-ended-by-itself-notification-ios-app
  skills: [tm-ios, tm-robustness, tm-testing]
  depends_on: [S4]
  gate_with: [S4]
  duties:
    - the delegate is set before didFinishLaunching returns, so a tap that launches the app is delivered
    - a tap with no session to offer lands on the Route tab and does nothing else
  allowed_paths:
    - iosApp/TrailMetrics/TrailMetricsApp.swift
    - iosApp/TrailMetrics/ContentView.swift
    - iosApp/TrailMetrics/SessionEndedNotificationTap.swift
    - iosApp/TrailMetricsUITests/Tracking/SessionEndedNotificationUITests.swift
    - shared-uitest/src/iosMain/kotlin/dev/roozbahani/trailmetrics/uitest/UiTestScenario.kt
    - shared-uitest/src/iosMain/kotlin/dev/roozbahani/trailmetrics/uitest/UiTestModule.kt
    - shared-uitest/src/iosMain/kotlin/dev/roozbahani/trailmetrics/uitest/UiTestFakes.kt
  acceptance:
    - D5 as approved. The collector starts once, after Koin, in TrailMetricsApp; TrailMetricsAppDelegate is the notification delegate.
    - The app chooses the NotificationCenterClient once at launch and gives the same one to the collector and to every TrackingViewModel
      it builds (D4, "UI tests"): the fake under UITEST_SEAM with a scenario, except RouteEndReached; the real one otherwise. Shown by
      the existing planned-route UI tests (TrackingFinishTwiceUITests, FinishedSessionDiscardUITests, LiveActivityStopUITests and the
      others that start a planned session) passing unchanged on the full iOS UI run with no system alert; any UI test that has to
      dismiss an alert it did not have before is a failure of this subtask.
    - A UI-test scenario (provisional `RouteEndReached`) walks a planned route to its last point; a UI test (provisional
      `SessionEndedNotificationUITests`) sees the Finish card, and, with the app in the background, opens Notification Center (the
      LiveActivityStopUITests pattern), taps the notification and sees the Finish card. If the simulator's Notification Center cannot be
      driven reliably (3 local runs, 0 failures required), the tap part becomes a human check with that reason.
  tier2: SessionEndedNotificationUITests. Human check: the epic's locked-device check on iOS.
```

## Waves

- Wave 1: S1 ∥ S2 (disjoint: `domain/**` files vs `data/src/androidMain/**` and two Android test files; one hotspot each)
- Wave 2: S3 ∥ S4 (disjoint: `data/src/androidMain/**` and `androidApp/app/src/{test,androidTest}/**` vs `iosApp/Packages/Tracking/**`;
  S3 needs S2 for `TrackingService.kt` and `strings.xml`)
- Wave 3: S5 (after S4; `iosApp/TrailMetrics/**` and `shared-uitest/**`, which no other subtask touches). S4 and S5 are one integration unit
  (`gate_with`): the gate runs once on S4 plus S5, each is reviewed on its own, and S4 is merged first on that gate result
  (`subtask-merge.md`, step 7). Alone, S4 would show the notification alert in the planned-route UI tests (D4, "UI tests").

Coverage floors (`config/kover-floors.properties`) are one file for all modules, so no subtask writes it: the orchestrator raises the floors
of `domain` and `data` by the ratchet rule in one commit before the board commit, from the measured `koverLog` of the integrated branch.

## Responsibilities moved

- **Responsibility:** telling the user that a session ended by itself (old owner: none, the only signs were the foreground notification
  disappearing and the Live Activity ending; new owner: the manager's event (S1) and one collector per platform (S3, S4/S5)).
- **1. Lifetime.** The collector lives as long as the process, longer than the screen and the service. Events that end what it holds:
  Finish saves -> state Idle -> collector removes the notification -> S3 `finishing the session removes it`, S4
  `test_leavingFinished_removesTheNotification`; discard -> same -> S3 `discard posts nothing` plus the removal test; a new session -> same
  -> S3 `a new session removes it`; process death -> the posted notification stays in the system, the Finished session stays in the store,
  a tap restores it -> S3 instrumented test, S5 UI test; process death between the event and the post -> no notification -> open risk:
  the window is the time of one `notify()`/`add`; the Finish card is still offered on the next launch.
- **2. Ordering and timing.** The event comes after `stop()` has made the state Finished and has queued its save -> S1 `the route's end
  emits one event with the finished distance and time`; the save may finish after the post, and a tap that restores from the store reads
  the store -> open risk: a tap faster than the Room write after a process death; the write is milliseconds and a process death in that
  gap is the same case as above.
- **3. External resources.** The posted notification -> removed by the collector on leaving Finished, by auto-cancel on Android tap, by the
  system on iOS tap -> tests named in 1; the iOS background task -> ended in a `defer` on every path, denied authorization included -> S4
  `test_denied_postsNothingAndThrowsNothing`; the Android collector's scope -> app lifetime, never cancelled -> by design, one per process,
  S3 `starting the notifier twice collects once`.
- **4. Threads and contexts.** Android: the event is sent on the manager's scope (`Dispatchers.Default`); the collector runs on its own
  `Dispatchers.Default` scope; `NotificationManagerCompat.notify/cancel` are thread-safe -> Robolectric tests; locked device -> open risk
  until the human check (5 runs, reading `adb shell dumpsys notification`). iOS: SKIE delivers on the collector's task; the collector is
  `@MainActor` and calls `UNUserNotificationCenter` async APIs -> S4 tests; on a locked device -> open risk until the human check (5 runs,
  reading Notification Center).
- **5. Exit paths.** Route end -> Finished, one notification; the in-app Stop, Discard, the Live Activity's Stop and the Android
  notification's Stop -> the state each leaves today (unchanged), none; permission denied -> Finished, none, no error; process death after the post -> Finished in the store, notification
  kept, tap restores -> tests and checks named above.

## Existing tests that pin behavior the epic changes

Searched by behavior in `domain/src/commonTest`, `data/src/androidHostTest`, `androidApp/*/src/{test,androidTest}`,
`iosApp/Packages/Tracking/Tests` and `iosApp/TrailMetricsUITests`: the strings "Tracking...", "Paused - ", the channel name and id, notification
ids, `stopCallCount` at the route's end, the Finish card at the route's end, and the notification permission request.

- `TrackingNotificationTextAndroidHostTest` (`data/src/androidHostTest`), asserts "Tracking...1.23 km", "Paused - 850 m" and "Setting
  up...": **changed by S2** to the new Tracking and Paused texts; "Setting up..." kept.
- `TrackingNotificationResourcesAndroidHostTest`, asserts the `tracking_notification_*` keys exist: kept (the keys stay).
- `TrackingServiceNotificationTest` (`androidApp/app/src/test`), asserts title "TrailMetrics", text "Setting up...", channel "Tracking",
  the body's `ACTION_OPEN_TRACKING`: kept; S2 adds cases. S3 moves the PendingIntent builder; the assertion on the body's intent must stay
  green unchanged.
- `NotificationBodyOpensTrackingTest` (`androidApp/app/src/androidTest`), finds the notification by `By.textContains("Tracking...")`:
  **changed by S2** to the new tracking text (the owner's decision of 2026-12-01; the first version of this plan missed it).
- `KoinGraphAndroidTest` (`shared/src/androidHostTest`), resolves every definition of the Android graph with no Context: **changed by
  S3**, whose `SessionEndedNotifier` single needs the application Context. It joins `notResolved` with a comment like the Play Services
  client's, and `SessionEndedNotificationOpensFinishCardTest` asserts the notifier is in the graph, so a broken binding (which
  `TrackingService` reads with `getOrNull`) fails a test (the owner's decision of 2026-12-02; the first version of this plan missed it).
- `RestoredNotificationAndroidHostTest`, `TrackingServiceTeardownTest`, `NotificationStopEndsSessionTest`,
  `ExternalStopIntentLeavesSessionTest`: kept unchanged (channel 1 and 2, teardown and intents do not change).
- `TrackingSessionManagerRouteCompletionTest` (all cases, including `stop is a no-op in idle and finished` and `the session ends at the
  route's end with nobody collecting any flow`): kept unchanged.
- `TrackingScreenTest` "permission requested on first composition" (`androidApp/feature-tracking`): kept (D3 asks nothing new).
- iOS `TrackingViewModelRouteCompletionTests.test_reachingTheRouteEnd_finishesTheSessionWithoutAView`,
  `TrackingViewModelLiveActivityTests.test_sessionFinishedByTheManager_endsTheLiveActivityOnce`, `LiveActivityLinkTests`,
  `TrackingFinishTwiceUITests`: kept unchanged. Every iOS UI test that starts a planned session (`TrackingFinishTwiceUITests`,
  `FinishedSessionDiscardUITests`, `LiveActivityStopUITests` and the others found by their scenarios): kept unchanged, with no
  notification alert, because the app gives them the fake client (D4, "UI tests"). S4's change to `TrackingViewModel` (the authorization request at a planned start) must leave
  every `TrackingViewModel*Tests` case green with the fake client.

## Acceptance coverage

| Goal criterion | Subtask | Check that proves it |
|---|---|---|
| One domain event at the route's end only | S1 | `TrackingSessionManagerSessionEndedByItselfTest` |
| Android notification at the route's end, not on Stop/Discard | S3 | Robolectric tests of S3 |
| Android tap opens the Finish card | S3 | `SessionEndedNotificationOpensFinishCardTest`; human locked-device check |
| iOS notification at the route's end, not on Stop/Discard | S4 | Swift tests of S4 |
| iOS tap opens the Finish card | S5 | `SessionEndedNotificationUITests`; human locked-device check |
| Android foreground text has a space and the elapsed time | S2 | `TrackingNotificationTextAndroidHostTest`, `TrackingServiceNotificationTest` |

## Re-plan triggers

- S1 finds that a non-suspending send after `stop()` does not reach the channel (the cancelled collector), or that the event needs a
  constructor change: stop, the owner decides the event's shape again (D1).
- S3 cannot start the collector before a session can end without building the manager on the main thread: stop, D3 is decided again.
- S5's UI test needs a change outside its paths (`project.pbxproj`, a new UI-test target setting): stop and ask.
- The locked-device check shows the iOS app suspended before the post in any of the 5 runs: stop and report. No alternative exists
  in this design (the end is not known in advance, so the notification cannot be scheduled ahead); the owner decides whether the gap
  is accepted.

## Epic-level Tier 2 (on the integrated branch before merge to main)

- The event's rules are covered once, in `domain`, by `TrackingSessionManagerSessionEndedByItselfTest` on both targets.
- Android: plan a short route, Start, play the emulator's route playback to the route's end with the screen locked; 5 runs. Each run
  reads `adb shell dumpsys notification` for one notification on `session_end_channel` and none on `tracking_channel`; unlock, tap it: the
  Finish card shows; Finish saves one History entry and the notification is gone. One more run with Stop before the end: no notification.
  Reason for a human check: the real lock screen and shade of a device are not driven by any test here.
- iOS: the same on the simulator with a simulated route and the device locked (Cmd+L), 5 runs, reading Notification Center; one run with
  the app killed after the post, then a tap: the app launches on the Finish card. Reason: the same, and the background suspension of a real
  locked process.
- Final smoke check: walk a short route with the screen on, on both platforms: the Finish card and the notification appear at the end
  (D6), the Android foreground notification read "Tracking · <distance>" with a running timer during the walk (D8), and Start, Pause,
  Resume, Stop behave as before.

## The epic's board commit (not a subtask)

The last commit of the integration branch (`tm-pr-workflow`, "Board", rule 5): deletes the records `session-ended-by-itself-notification`
and `android-tracking-notification-content`; adds the records for drift and follow-ups the subtasks reported in the run record; sets this
plan's Status to `done`. The sweep of "Docs follow the code you changed" runs on the integrated branch before it, including `tm-kmp-shared`,
"Events that must not be silently dropped" (it may name the new buffered event as the second example), `tm-robustness`'s notification line,
and the `README.md` of `domain` and `data`.
