# Board

The backlog of what the agent does not do on its own: open epics, owner decisions or designs the
owner opened, findings of an owner-opened sweep, flakes at count 3 and the records of a roadmap step. A follow-up
found while a
task is done is an entry of the local queue, not a record, also when it needs the owner
(`pr-workflow`, "Board", rule 1). It is not a plan or a status tracker: if a record exists, the
item is open. Records are only added,
deleted, narrowed when partly done, or given a new Order to make room for an insertion. They
never move between sections.

Sections are by type: **Epics** (multi-PR, plan under `docs/epics/`), **Tasks** (one PR),
**Drift** (docs/skills/comments that disagree with the code, found but not fixed). Each
record is a `### <slug>` heading (kebab-case, unique, descriptive, never a counter) followed by
these fields, in order: Type (epic | task | drift), Area, Order, After (optional), Source,
Problem, Done when, Refs, and, for a record of a roadmap step, the optional link fields Roadmap step, Design ids and
Epic.

- **Roadmap step** is the step id of `docs/roadmap.md` (`P<n>` or `W<n>`); **Design ids** the folder names under
  `design/`, separated by commas; **Epic** the plan's file name under `docs/epics/`, without `.md`, once the step is
  planned. Design ids and Epic need Roadmap step. `scripts/check-board.sh` checks their form; that each one exists is
  the link check's.

- **Order** is an integer, unique across the whole file. Ascending Order is the execution
  order across all three sections (lowest first). New values use gaps of 10 so a record can
  be inserted between two others. Within each section, records are sorted by Order.
- **After** lists the slugs (comma-separated) that must be gone from the board before this
  record may start. Each must exist, have a lower Order, and not form a cycle.
- Order does not replace planning: an epic still needs a human-approved plan under
  `docs/epics/` before any work starts.

`scripts/check-board.sh` checks this format (it runs first in `scripts/pre-push-check.sh` and
in CI); `scripts/check-board.sh --next` prints the record to take next. Rules for adding and
deleting records: the "Board" section of `.claude/skills/pr-workflow/SKILL.md`.

## Epics

### ios-release-readiness
- Type: epic
- Area: iosApp, shared, docs
- Order: 65
- Source: owner decision 2026-11-16 (iOS skills spike follow-up)
- Problem: The iOS app has never been prepared for a distributed build. The plan, approved by the owner on 2026-12-08, is `docs/epics/ios-release-readiness.md`: its item table (privacy manifests, the release framework, the Always request, signing and TestFlight, the version policy, the privacy and App Privacy inputs, review notes, the restricted directions keys), the parity with Android, the owner's six decisions and the PRs in queue order. Reason for a record: an epic, with owner-level parts (the Apple account, signing, App Store Connect).
- Done when: every PR of the plan's table is merged or declined with a reason, and `docs/release/ios-app-store.md` lists the owner's remaining steps.
- Refs: `docs/epics/ios-release-readiness.md`; `iosApp/TrailMetrics/Info.plist`; `iosApp/TrackingWidget/`; `docs/release/`.

### performance-baseline-remaining-metrics
- Type: epic
- Area: androidApp, iosApp, docs/performance
- Order: 695
- Source: owner decisions 2026-11-26 (performance budget)
- Problem: `docs/performance/README.md` defines seven metrics with the same names on both platforms; the owner's three tasks of 2026-11-26 measure only `cold_start_first_frame_ms` (queue entries `android-cold-start-macrobenchmark` and `ios-cold-start-launch-metric`). Not measured on either platform: `first_map_frame_ms`, `history_scroll_jank_pct`, `tracking_2h_memory_mb`, `tracking_2h_cpu_pct`, `alloc_per_location_update_bytes`; `cold_start_fully_drawn_ms` is not defined because neither app has a fully-drawn point. Each needs its own harness: a trace section or signpost at the map's first render, a seeded History list of a fixed size, a fake 1 Hz location feed that runs a session for 2 hours, an allocation count over a counted run of updates. Reason for a record: an epic (ten measurements on two platforms, each with its own harness), with owner decisions in it: what the fully-drawn point is (a product choice), whether the measured build carries the owner's Maps key (`first_map_frame_ms` measures nothing without it, and the agent never reads the key), the History seed size, and two 2-hour runs that each hold the Mac's heavy-run lock for their whole length.
- Done when: A human-approved plan exists under `docs/epics/`; every metric of `docs/performance/README.md` has a baseline on both platforms or a recorded owner decision not to measure it; each baseline cell names its setup and links its measurement file.
- Refs: `docs/performance/README.md`; `docs/performance/android-baseline-profile.md`; `android-first-minified-release-build`; `docs/release/ios-release-build.md`; `epic-orchestration` skill.

## Tasks

### notification-controls
- Type: task
- Area: domain, data, shared, androidApp, iosApp
- Order: 50
- Source: roadmap step P8, started by the owner on 2027-01-01
- Problem: The tracking notification (Android) and the Live Activity (iOS) offer no Pause and no Resume, and their layouts differ. The design is `design/notification/spec.md` (states `notification.waiting`, `notification.recording`, `notification.paused`, `notification.island`, `notification.stale`). One task, no epic (owner decision of 2027-01-01).
- Done when: pause, resume and stop work from the Android notification and the iOS Live Activity as the spec says, with the app in the background and the screen locked, with tests of each state, of a button that no longer fits the state, and of a paused session that does not turn into `notification.stale` while it can be resumed. The owner's check on real devices, the last item of P8's definition of done, stays with the step in `docs/roadmap.md`.
- Refs: `design/notification/spec.md`; `design/notification/index.html`; `design/tracking/spec.md` (`tracking.stop-sheet`); `docs/roadmap.md` (P8).
- Roadmap step: P8
- Design ids: notification

### detekt-typed-rules-after-kotlin-2-4-support
- Type: task
- Area: config, scripts
- Order: 54
- Source: PR for no-println-text-check (owner request, 2026-11-18)
- Problem: detekt 1.23.8 embeds Kotlin 2.0.21 and cannot read the metadata of Kotlin 2.4 libraries, so a call of a Kotlin-declared function (`println`, `delay`, `runCatching`) stays unresolved in the typed run (`config/detekt/detekt.yml`, `LEARNINGS.md`). Four rules are off or do not fire for that reason: `RedundantSuspendModifier` (2 false hits on `main` at the time), `SuspendFunSwallowedCancellation` (did not report a planted `runCatching { delay(1) }`), `UnsafeCast` (the compiler rejects the same casts first, so this one may stay moot) and `ForbiddenMethodCall` for `println`/`print`, which `scripts/check-no-println.sh` covers as text meanwhile. Reason for a record: it waits for a detekt release the owner chooses to move to (a dependency change, not an agent follow-up).
- Done when: detekt is upgraded to a release that resolves Kotlin 2.4 library calls; `RedundantSuspendModifier`, `SuspendFunSwallowedCancellation`, `UnsafeCast` and `ForbiddenMethodCall` for `println`/`print` are measured again on a planted case each and enabled where they fire (the reason lines in `config/detekt/detekt.yml` and the `tm-robustness` "Mechanical rules" list updated to match); `scripts/check-no-println.sh`, its gate and CI steps, self-test, index line and CODEOWNERS lines are removed if `ForbiddenMethodCall` replaces it.
- Refs: `config/detekt/detekt.yml`; `build.gradle.kts` (`detektTyped`); `scripts/check-no-println.sh`; `tm-robustness` ("Mechanical rules"); `LEARNINGS.md` ("Typed detekt: a Kotlin 2.4 library call is unresolved").

### ios-privacy-manifest-first-upload-check
- Type: task
- Area: iosApp
- Order: 69
- Source: owner decision 2026-11-16 (open human checks of PR #322 and #325)
- Problem: Part of the epic `ios-release-readiness`. The privacy manifests of PR #322 (app and widget; the Maps SDK ships its own, the KMP framework has none and is covered by the app's) cannot be checked by any test and were written from secondary sources, because Apple's own page did not load. Reason for a record: an owner decision of 2026-11-16 to track this check here; it needs the owner's Apple account, at the first TestFlight upload, and the owner decides when it is done.
- Done when: At the first TestFlight upload the owner (1) reads App Store Connect's processing email for missing declarations (ITMS-91053 and similar), (2) checks the reason codes `CA92.1` (user defaults) and `C617.1` (file timestamps) against Apple's own list of required-reason API categories, and (3) checks that precise location declared as collected, not linked and not for tracking, matches the App Privacy label answers; the manifests are corrected if any of the three differs, and this record is deleted.
- Refs: `iosApp/TrailMetrics/PrivacyInfo.xcprivacy`; `iosApp/TrackingWidget/PrivacyInfo.xcprivacy`; `ios-release-readiness`; `tm-ios` ("Architecture", privacy manifests).

### ios-dynamic-type-beyond-the-pass
- Type: task
- Area: iosApp
- Order: 76
- Source: owner decision 2026-11-16 (iOS skills spike follow-up)
- Problem: The accessibility pass on the production screens (queue PR) covers labels, grouped metric cells, scaled sizes and Reduce Motion. Layouts at the largest Dynamic Type sizes (wrapping, scrolling, the Live Activity and widget) are not checked. Parked as a product and design decision.
- Done when: The largest accessibility sizes are checked on every screen and the widget, the layout decisions are made, and a UI test or audit covers them.
- Refs: `iosApp/Packages/*/Sources`; `iosApp/TrackingWidget/`; `tm-ios` ('Accessibility', `strings-and-accessibility.md`).

### store-assets
- Type: task
- Area: iosApp, androidApp
- Order: 77
- Source: owner decision 2026-11-16 (iOS skills spike follow-up)
- Problem: Store assets (icon set, screenshots, description, keywords, category) do not exist. Parked as a product decision.
- Done when: The assets exist for the stores the owner publishes to, and are named in the release plan of `ios-release-readiness`.
- Refs: `ios-release-readiness`.

### ios-accessibility-manual-pass
- Type: task
- Area: iosApp
- Order: 79
- Source: owner decision 2026-11-16 (open human checks of PR #322 and #325)
- Problem: Part of the epic `ios-release-readiness`. The accessibility pass of PR #325 is checked by `AccessibilityAuditUITests` (element descriptions and hit regions, run in the gate), but not Reduce Motion, the scaled zoom buttons at large text sizes, the widget's grouping on the lock screen or how the screens sound. Reason for a record: an owner decision of 2026-11-16 to track this pass here; it is the owner's manual pass on a device, needed before a release and not before a merge, and the owner decides when it is done.
- Done when: The owner has done a manual pass with VoiceOver, Reduce Motion and the largest text size: on Route the top bar and zoom buttons read "User Profile", "Reset", "Zoom in", "Zoom out"; in History and Details the metric cells read as label and value pairs and the type icon is skipped; with Reduce Motion on, Zoom in jumps and the maps follow a position without panning animation; at the largest text size the zoom buttons keep their size, stay tappable and show their large content viewer on a long press; the Live Activity on the lock screen reads each metric as one element; findings are fixed or declined, and this record is deleted.
- Refs: `iosApp/TrailMetricsUITests/Accessibility/AccessibilityAuditUITests.swift`; `iosApp/Packages/Route/Sources/Route/GMSMapView+ReduceMotion.swift`; `ios-release-readiness`; `ios-dynamic-type-beyond-the-pass`; `tm-ios` ("Accessibility", `strings-and-accessibility.md`).

### android-first-minified-release-build
- Type: task
- Area: androidApp/app, release
- Order: 630
- Source: spike android/skills 2026-11-15
- Problem: Needs the owner (owner decisions of 2026-12-07; the rest of the record was done in the PR that turned R8 on). One step is left: the owner's final smoke run of the signed bundle from the internal track, for what `MinifiedAppSmokeTest` cannot reach (a generated route, a recorded session with its notification and Stop, its save, Details, the map tiles, a crash report in Firebase). The bundle is signed in Android Studio with the owner's upload key; the build has no signing config, by decision. The Maps key restriction is a step of `android-play-release-checklist`.
- Done when: the owner has run the signed minified bundle through Route with a generated route, Tracking with a started and finished session, History and Details, and reported the result.
- Refs: `androidApp/app/build.gradle.kts`; `docs/release/android-release-build.md`; `androidApp/benchmark` (`MinifiedAppSmokeTest`).

### android-play-release-checklist
- Type: task
- Area: release (Play Console, not code)
- Order: 670
- Source: spike android/skills 2026-11-15
- Problem: Needs the owner: the steps are his, in Play Console and Google Cloud Console. What he pastes or answers is prepared in `docs/release/android-play-console.md` (the foreground-service declaration text, the data safety answers with the Crashlytics rows and the no-backup decision, the privacy policy inputs), each requirement with the Google page it rests on. Left, all the owner's: record the foreground-service video and enter the declaration; turn on GitHub Pages (`main`, `/docs`) so `docs/privacy-policy.html` is published, and enter its URL; content rating, target audience and the other App content declarations; add the release SHA-1 (Play App Signing's included) to the Maps SDK key, which is restricted by API, package name and one SHA-1 since 2026-12-23; create the internal testing track and its testers; check the target SDK requirement; the data safety form before any track beyond internal; the fine-location declaration that becomes mandatory on 2027-01-27.
- Done when: each owner step of `docs/release/android-play-console.md`, section 5, is done and the first internal-testing release is accepted.
- Refs: `docs/release/android-play-console.md`; `docs/release/android-release-build.md`; `android-first-minified-release-build`.

### privacy-policy-revision-before-public-release
- Type: task
- Area: release (docs/privacy-policy.html)
- Order: 677
- Source: owner decision 2026-12-10
- Problem: `docs/privacy-policy.html` is the owner's first version of the privacy policy, accepted without a detailed read (owner decision of 2026-12-10) and published with GitHub Pages for the store listings and the in-app links. It must be revised before the first public store release: the monetization plan, an app-specific contact address instead of the owner's personal one, and whether an Impressum is needed. Reason for a record: an owner decision; the text and the answers are the owner's.
- Done when: the revised policy, covering those three points, is in `docs/privacy-policy.html` on `main` before the first public store release (any track beyond internal testing on Play, any App Store release).
- Refs: `docs/privacy-policy.html`; `docs/release/android-play-console.md` (section 4); `docs/release/ios-app-store.md` (section 2); the in-app links (`PrivacyPolicy` in `androidApp/feature-route` and in the iOS Route package).

### android-tracking-service-restart-and-battery-killing
- Type: task
- Area: data (TrackingService), androidApp
- Order: 680
- Source: spike android/skills 2026-11-15
- Problem: Needs a real Android device, which the agent does not have; no test can show it. Doze and vendor background killers (the usual field complaint of trackers: "my run stopped") are not handled: nothing asks the user to exempt the app and nothing detects an unexpected stop. Settled on 2026-11-27 (owner, emulator, `kill -9` of the process during tracking): the system restarts `TrackingService` after about 1 s with no foreground-service exception, the restored session comes back Paused with the notice "Paused - 625 m, tap to continue", tapping it opens the app, Resume from the foreground continues recording, and the notification texts and its Stop action are right. Owner decision 2026-11-27: accepted behavior; a restored session is always Paused and recording continues only after the user's Resume in the foreground, so reading location from a background restart does not arise. Reason for a record: a device check the owner does at the Android release.
- Done when: at the Android release, the owner has tracked on one battery-optimised real device with Doze and the vendor's background killer active, the result is written down, and the owner decided what the app does about it (a code fix, a notice, or the accepted limit).
- Refs: `data/src/androidMain/kotlin/dev/roozbahani/trailmetrics/data/tracking/TrackingService.kt`, `RestartAction.kt` (`handleRestart`); `tm-robustness` R2.

### cold-start-real-device-baseline
- Type: task
- Area: docs/performance, androidApp, iosApp
- Order: 692
- Source: owner decisions 2026-11-26 (performance budget); local review of the iOS cold start PR
- Problem: Every `cold_start_first_frame_ms` number in `docs/performance/` is of an emulator or a simulator (the owner's "local runs first"): iOS on the pinned simulator, Android on the gate's AVD. Neither says what a phone does. Reason for a record: it needs a real device of each platform, which the agent does not have, and the owner's choice of which devices.
- Done when: `cold_start_first_frame_ms` has a baseline on a named real device of each platform (same test, same build as the emulator or simulator baseline, its runs recorded), or the owner decided not to take one.
- Refs: `docs/performance/README.md`; `docs/performance/ios-cold-start.md`; `performance-baseline-remaining-metrics`.

### flake-android-ui-minified-smoke-emulator-reboot
- Type: task
- Area: androidApp/benchmark (`MinifiedAppSmokeTest`), scripts (the gate's Android UI step)
- Order: 700
- Source: local gate on commit 90bc6364 (#685), 2026-12-21; escalated at count 3 from the entry `android-ui-minified-smoke-emulator-reboot` in `CI_FLAKES.md`
- Problem: A flake at count 3 (`pr-workflow`, "Flake log"). The gate's Android UI step failed three times in the minified app's smoke step (`androidApp:benchmark:connectedBenchmarkAndroidTest`) with "com.android.ddmlib.AdbCommandRejectedException: device offline", and each time the next gate run on the same commit passed: 2026-12-07 (f205e7e0, #542), 2026-12-16 (a87697ee, #651) and 2026-12-21 (90bc6364, #685). The first two kept device logs start at a fresh boot (the emulator rebooted during the test); dropping the test's mock location (#544) did not stop it. On 2026-12-21 the 35 instrumented tests had all passed, and in the smoke step the device went offline when the test's results were collected ("Failed to retrieve additional test outputs from device", right after "Starting 1 tests"); `AndroidTestApkInstallerPlugin.afterAll` failed after that. The cause is not known: the device log was taken only after the failure, by when the emulator had rebooted. Since the entry `android-ui-gate-keeps-device-log-from-start`, a failed Android UI step also keeps the device log streamed from the emulator's start, the emulator's own log, and the boot reason and kernel crash records. The owner decided on 2026-12-21: no retry of the smoke step, no new emulator, and no change of the system image or the AVD's size until that data exists.
- Done when: the evidence of the next failure (`gate-logs/<run>/<n>-Android-UI-tests-logcat-stream.log`, `-emulator.log` and `-boot.log`) names the cause, and the cause is fixed, shown on 5 consecutive passing gate runs of the Android UI step (`scripts/ui-flake.sh` history). A fix that changes the emulator setup waits for the owner. If it never recurs, the owner closes the record.
- Refs: `CI_FLAKES.md` (`android-ui-minified-smoke-emulator-reboot`); `androidApp/benchmark` (`MinifiedAppSmokeTest`); `scripts/android-ui-tests.sh` ("The device log from the start of the run"); `scripts/ui-flake.sh`; #544 (the mock location dropped).

### android-moved-3d-map-after-a-turn
- Type: task
- Area: androidApp/feature-tracking (`TrackingCamera`, `TrackingMapLayout.kt`)
- Order: 710
- Source: owner decision 2026-12-26 (acceptance of the fix unit F1 of the Tracking epic)
- Problem: On Android, a Tracking map that was moved by hand in 3D may stand a little beside its place after the phone is turned. It is expected from a measured rule of the Maps SDK (a padding set later leaves the view as it is and gives the map another target; `positionToAskFor` makes up for it in the app's own moves), because after a turn the padding is set when the new map already exists. It has not been seen or measured on an emulator or a phone. The JVM test of the turn (`TrackingScreenCameraTest`, "a turn to landscape keeps the session, the open sheet and a stopped following in its place") sets `ignoresPadding`, so it does not cover this. Reason for a record: the owner asked for it, and the owner's check on a real phone is part of it.
- Done when: the place of the map's middle before and after a turn (portrait to landscape and back, 3D, map moved by hand) is measured on the emulator, and the owner's phone check is known. If the map shifts, it is fixed with a test that is red before the fix, and the JVM test runs without `ignoresPadding`; if it does not, the test's comment says so. Then this record is deleted.
- Refs: `androidApp/feature-tracking/src/main/kotlin/dev/roozbahani/trailmetrics/feature/tracking/TrackingCamera.kt`; `androidApp/feature-tracking/src/main/kotlin/dev/roozbahani/trailmetrics/feature/tracking/TrackingMapLayout.kt`; `androidApp/app/src/androidTest/kotlin/dev/roozbahani/trailmetrics/seam/TrackingMapViewSwitchTest.kt`; `design/tracking/spec.md`.

### release-step-calls-main-ui-run
- Type: task
- Area: scripts, release
- Order: 910
- Source: owner queue of 2026-11-15, step 3
- Problem: Needs the owner's decision and design: nothing in this repository releases yet (no tag, signing or store-build step; see `android-first-minified-release-build` and `docs/release/ios-release-build.md`), so nothing calls `scripts/main-ui-run.sh --release`, which exits 0 only when the full UI run of the current `main` is green (it runs that run first when it is due). Low priority.
- Done when: a release step exists and its first action is `scripts/main-ui-run.sh --release`; the step stops when that exits non-zero, and a test or self-test of the step shows it.
- Refs: `scripts/main-ui-run.sh`; `.claude/skills/agent-loop/SKILL.md` (section 9).

### ci-platform-scope-first-runs-check
- Type: task
- Area: ci, scripts
- Order: 920
- Source: owner decision 2026-12-08 (task ci-platform-scope)
- Problem: A push of `main` whose files can affect one platform only now runs that platform's build job alone (`.github/workflows/ci.yml`, `plan` decision `android` or `ios`; `scripts/classify-changes.sh`, "CI platform"). The job conditions and the result jobs were checked locally (self-tests, the result jobs' shell over every decision and result), but no such run of `main` has happened yet, so the behaviour on GitHub is not verified. Reason for a record: the owner opened this check on 2026-12-08.
- Done when: the first android-only and the first ios-only push run of `main` have been read, and each shows the other platform's build job skipped, `scripts/main-ci-status.sh --recent` printing it as `success android-only` or `success ios-only`, and both `Android — all stages` and `iOS — all stages` passed; then this record is deleted.
- Refs: `.github/workflows/ci.yml` (jobs `plan`, `android-build`, `ios-build`, `android`, `ios`); `scripts/classify-changes.sh`; `scripts/main-ci-status.sh`.

## Drift
