# TrailMetrics roadmap

Owner: Ali. Last updated: 2027-01-02.

This file answers three questions: what is the finished product, where do we stand, and where do we go next.
It has two tracks: the **product track** (what ships to users) and the **workflow track** (the reusable way of working, later packaged as a Claude Code plugin).

## How to use this file

- A step is **never deleted**. When its definition of done is met, tick it (`- [x]`) and write the merge commit or PR next to it.
- Each step becomes one or more **board records**. Board records are deleted when done; the step here stays.
- Each step with real work gets an **epic plan** under `docs/epics/`. The plan names its roadmap step, its board records and the design files it implements.
- A design for a step lives in `design/<feature>/` (spec and mockup). A step with a design is not started before its design is delivered.
- A step's definition of done is the only test of "done". Anything not listed there is not part of the step.
- Changing a definition of done, adding or dropping a step needs the owner's decision.

## How a step starts

The same order for every step. A step with no design (for example P2) skips items 2 and 3.

1. The owner names the step to start.
2. Chat Claude writes the design and `design/<feature>/spec.md` for the step and delivers them as a zip with an md5 list.
3. The agent copies the delivered files into `design/` byte for byte (it never edits them), and chat Claude checks the md5 values on `main`.
4. The agent adds the board records for the step. Every record names its roadmap step id and links the design and the spec.
5. Then the work follows its size:
   - A simple task: the owner tells a session to do the board record. The record already carries the links, so the task needs no more text.
   - An epic: the agent plans it from the board record into `docs/epics/<name>.md`. The plan names the roadmap step and the board record, and links the design and the spec. Chat Claude and the owner review the plan; the owner then gives the run command.
6. Each board record is deleted by the PR that does its work. When the definition of done is met, the step is ticked here with its merge commit or PR, and that PR deletes the step's records that are still left.

## How the links work

Every link runs both ways and uses stable ids, so each side can be checked against the other.

- **Step id**: `P1` to `P10`, `W1` to `W7` (this file).
- **Design id**: the folder name under `design/` (`route`, `tracking`, ...). The first lines of its `spec.md` hold `design_id`, `roadmap_step` and `board_records`.
- **Board record id**: the record name. Each record holds `roadmap_step`, `design_ids` and, once planned, `epic`.
- **Epic id**: the plan file name under `docs/epics/`. Its header holds `roadmap_step`, `design_ids` and `board_records`.
- **In this file**: each step's `Design:` line lists its design ids, and its `Board:` line lists its board records and its epic.

Rules:

- The agent creates a step's board records in the same PR that brings the design into `design/`, and fills the step's `Board:` line in this file in that PR.
- The agent never edits files in `design/`. So chat Claude chooses the board record names and writes them into the spec's `board_records` before delivery. The agent uses exactly those names.
- A link check script fails a PR when a link is missing or points to nothing. Its time cost and when it runs are stated in its plan before it is added.

## The finished product (phase 1)

TrailMetrics is a free fitness tracker for **iPhone and Android**, English only, published on the App Store and on Google Play. No ads, no purchases, no accounts, no server. All data stays on the phone.

A user can:

1. Plan a route on a map (walk, run, cycle), with the right directions mode per activity.
2. Record the activity with live tracking in 2D or 3D, in portrait and landscape, with controls in the notification.
3. See each finished activity in History and Detail, and repeat its route.
4. See a streak of active days.
5. See local statistics by week, month and all time.

Not in phase 1: LLM features, server sync, accounts, subscription, calorie intake, units setting (km/mi), GPX export, HealthKit / Health Connect, iPad, Persian or any other language.

## Where we stand (2027-01-02)

- Gate, hooks, local reviewer, epic orchestration, performance scripts and the iOS release smoke test are in place and green on `main`.
- Design system tokens are in `design/tokens.json` and implemented (theme-tokens epic). The Route design is delivered in `design/route/`.
- The Route screen matches its design on both apps (P1, epic `route-redesign`, #661).
- Directions use the activity type's travel mode, and "no route found" is its own banner on both apps (P2, #683).
- The streak of active days is counted by one tested rule and shown as a pill on the Route screen of both apps (P3, #696).
- History and Detail match their design on both apps (P6, #704). Open in P6: the owner's check on a physical device.
- The workflow epic `neutral-workflow` is merged (see W1). The rule "read this roadmap first, start a step only when the owner names it", the two-way links and the link check are in place (W2).
- Dependency alerts are triaged: research only, no updates before the first release.
- A saved activity's route can be repeated from Detail on both apps, with Start only within 200 m of it (P4, #719). Open in P4: the owner's check of the green pin and of the 200 m limit outdoors.
- Tracking matches its design on both apps, in 2D and 3D, portrait and landscape (P5, #736; last change #769). The owner accepted and closed P5 on 2026-12-31. Not checked on a device: the 2D versus 3D ride test with battery, and what P5 names below.
- Pause and Resume in the tracking notification and the Live Activity work without opening the app, and Stop opens it with the stop sheet (P8, #780; on Android the numbers follow every 5 s, #782). The owner checked it on an iPhone and an Android phone.
- Not started: P7, P9 and P10. No Google Play Developer account yet.

## Fixed decisions

- English only. iPhone and Android only. Free, no ads, no purchases.
- iOS is published first. Android may follow later; there is no fixed gap.
- Tracking has a 2D/3D switch. 3D is the default until the user has chosen a view (owner decision of 2026-12-31, `design/tracking/spec.md`).
- A day is "active" when it has a saved activity. Day boundary is local midnight.
- Repeat route has no naming and no saved-routes list.
- Statistics are local only and show no pace charts, records or goals in phase 1.
- A revised privacy policy is required before any track beyond internal testing.

## Product track (phase 1)

Suggested order: P1, P2, P3, P6, P4, P5, P8, P10, P7, P9. Ids stay stable; the order may change by owner decision.
P9 preparation items (Play account, privacy policy) start early because they take days.

### P1 Route redesign
Design: `design/route/` (delivered). Board: `route-android-bottom-stack`, `route-android-settings-sheet`, `route-spec-match-check`.
- [x] Android: zoom buttons and Google logo are not covered by the bottom panel.
- [x] Android: sheet title, helper text and Cancel match the spec.
- [x] Spec text for the streak pill is corrected (see P3) in the next design delivery.
- [x] Route screen matches `design/route/spec.md` on iPhone and on Android: screenshots of every state in the spec attached to the PR. (#661, 8433f7a1)
- [x] Contrast check on the tokens used passes. (#661, 8433f7a1)
- [x] Both UI suites green on the merged commit. Owner checked it on a real device. (#661, 8433f7a1; the owner's check of 2026-12-18 was on the emulator and the simulator, and he had P1 ticked with it)

### P2 Directions by activity type
Design: none needed. Board: `directions-mode-by-activity-type` (one task, no epic: owner decision of 2026-12-21).
- [x] First verify what the directions request sends today (`DirectionsRepositoryImpl.kt` sends no `mode`). (#683)
- [x] Run and walk use walking, cycling uses bicycling, on both platforms. (#683)
- [x] A "no route found" state is shown on both platforms with a clear message and a way to change points. (#683)
- [x] Unit tests: request carries the right mode for each activity type; no-route result is handled. (#683)

### P3 Streak
Design: part of `design/route/` (pill). Board: `streak-rule-and-pill` (one task, no epic: owner decision of 2026-12-22).
- [x] Rule implemented as one tested function: last active day D; the streak is alive through D+6; on D+5 the pill is in warning with "Ends tomorrow"; on D+6 with "Ends today"; from D+7 the streak is 0 and the pill is hidden. The number is the count of active days in the chain. (#696)
- [x] Unit tests cover D+5, D+6, D+7, midnight boundaries, no activity at all, and two activities on one day. (#696)
- [x] Pill states match the spec on both platforms. (#696; the owner checked them on 2026-12-22 on the emulator, the simulator and an iPhone, and accepted three differences: the text size cap on iOS, the type style of the count and the corner radius)
- [x] Spec updated: D+5 "Ends tomorrow", D+6 "Ends today".

### P6 History and Detail redesign
Design: `design/history/` (delivered). Board: none (one task, no epic: owner decision of 2026-12-22).
- [x] Design delivered and approved by owner. (2026-12-22)
- [x] History and Detail match the design on both platforms, including empty state. (#704; `design/history/spec.md`, "Built", names what differs from the first delivery)
- [x] Detail has a "Repeat route" button (behaviour is P4). (#704, shown disabled)
- [x] Both UI suites green. (#704)
- [ ] Owner checked it on a real device. (Checked by the owner on 2026-12-23 on the Android emulator and the iOS simulator, not on physical devices.)

### P4 Repeat route
Design: `design/repeat-route/` (delivered). Depends on P6. Board: `repeat-route` (one task, no epic: owner decision of 2026-12-23).
- [x] "Repeat route" in Detail opens Route showing the planned route line if the activity has one, otherwise the recorded path. (#719)
- [x] The activity type is preselected from the original; the user can change it. (#719)
- [x] The user can start tracking from it. (#719)
- [x] Start is enabled only within 200 m of the nearest point of the route; farther away it is disabled and a warning says why (owner decision of 2026-12-23). (#719)
- [x] No pins in phase 1 (pins are not stored; storing them needs a database schema change and is out of scope). (#719)
- [x] Tests: planned route preferred over recorded path; type preselected; both platforms. (#719)

### P5 Tracking redesign, 2D/3D, landscape
Design: `design/tracking/` (delivered). Board: `tracking-redesign` (an epic); `android-tracking-service-restart-and-battery-killing` is related. Depends on P1.
- [x] Design delivered and approved by owner, including landscape. (2026-12-25)
- [x] Tracking screen matches the design on both platforms, in portrait and landscape (the iOS portrait lock is lifted for it). (#736, 6f8ed648; later design deliveries in #758, #759, #768 and #769)
- [x] The user can finish and save a session, with or without a route, once it has at least 200 m of recorded distance; a completed planned route can be saved at any distance (owner decision of 2026-12-25, which replaces "save any session" of 2026-12-23). (#736)
- [x] Stop in the notification (Android) and in the Live Activity (iOS) pauses, opens the app and offers Save, Resume and Discard; it no longer discards (owner decision of 2026-12-25, which replaces the one of 2026-11-28). (#736; covered by automated tests; Stop from the notification was not checked on a device)
- [x] 2D/3D switch works on both platforms, 3D is the default until the user has chosen (owner decision of 2026-12-31). In 3D the arrow and the map follow the compass, or the direction of travel when the compass is missing or unreliable; in 2D the arrow points along the current path and the phone's orientation has no effect (owner decisions of 2026-12-29, `design/tracking/spec.md`, "Behaviour"). (#736, #758, #768)
- [ ] Real-phone ride test of 2D versus 3D (battery and smoothness) is done by the owner and recorded here. (Not done; the owner closed P5 without it on 2026-12-31. On a real phone, a POCO, the owner found the map smooth and the arrow following the compass. Not checked on a device: 2D versus 3D on a ride with battery, standing still, leaving the route, and Stop from the notification. The owner will report problems if they show up.)
- [x] Both UI suites green. (The full run on `main` of 2026-12-31, on 79d08e37)
- Note (owner, 2026-12-24): an open repeated line that is started midway may never count as completed, because route progress only looks 10 points ahead.

### P8 Notifications
Design: `design/notification/` (delivered). Board: `notification-controls` (one task, no epic: owner decision of 2027-01-01).
- [x] On both platforms the tracking notification shows state-dependent buttons: recording shows Pause and Stop; paused shows Resume and Stop. (#780, b02ecd8a)
- [x] Buttons work with the app in the background and with the screen locked. (#780, b02ecd8a)
- [x] Tests for each state; owner checked it on real devices. (#780, b02ecd8a; the owner's checks of 2027-01-01 and 2027-01-02 on an iPhone and a POCO X5: Resume after about 8 minutes paused and locked, and Stop, work on both)

### P10 APK on GitHub Releases
Design: none needed. Board: none yet. Added by owner decision of 2027-01-01.
- [ ] A signed release APK is attached to a GitHub release of this repository.
- [ ] The README links to the latest release.
- [ ] The Maps keys in that APK are restricted to the app and its release certificate.
- [ ] The owner has installed it from the release page on a physical phone.

### P7 Statistics screen
Design: to be made. Board: none yet.
- [ ] Design delivered and approved by owner.
- [ ] Range switch: Week, Month, All.
- [ ] Four numbers with change versus the previous period: distance, active time, calories burned (labeled as an estimate), activity count.
- [ ] One bar chart with a metric selector (Distance, Time, Calories); tapping a bar shows its value.
- [ ] Breakdown by activity type; current and longest streak.
- [ ] Empty state for no data.
- [ ] Calculation functions have unit tests including empty ranges and range edges. Both platforms match the design.

### P9 First public release
Board: `ios-release-readiness`, `ios-privacy-manifest-first-upload-check`, `ios-dynamic-type-beyond-the-pass`, `ios-accessibility-manual-pass`, `store-assets`, `android-first-minified-release-build`, `android-play-release-checklist`, `privacy-policy-revision-before-public-release`, `cold-start-real-device-baseline`, `performance-baseline-remaining-metrics`, `release-step-calls-main-ui-run`, `ci-platform-scope-first-runs-check`, `detekt-typed-rules-after-kotlin-2-4-support`.
Starts only after `neutral-workflow` is merged and the product steps the owner wants in the first release are done.

P9a iOS (first):
- [ ] iPad removed from the Xcode project; iPhone only.
- [ ] Privacy policy revised and published at a public URL (no monetization, app email, Impressum).
- [ ] Support URL exists (App Store guideline 1.5).
- [ ] Owner decided the EU trader declaration; if trader, a non-home address is used.
- [ ] iPhone screenshots made; age rating questions answered, including calorie display.
- [ ] Privacy manifest passes the first upload check; accessibility and Dynamic Type passes done.
- [ ] Build uploaded, TestFlight checked on a real iPhone, submitted for review, approved and released.
- [ ] From April 2027 apps need the iOS 27 SDK and iPhone Duo screenshots; check before submitting.

P9b Android (may follow later):
- [ ] Google Play Developer account with identity verified (needs a physical Android phone, 10+; start early, verification can take days).
- [ ] Signed release bundle (minified) built; `ANDROID_CERT_SHA1_RELEASE` and the Play App Signing SHA-1 added to the directions key and the Maps SDK Android key.
- [ ] Closed test with at least 12 testers opted in for 14 days in a row (leaving and rejoining restarts the count), then production access applied for and approved.
- [ ] Store listing, data safety form, content rating done; released.

After release (not blocking): first dependency update is Kotlin 2.4.21 with SKIE 0.10.16; open alerts #46, #35, #55, #56 are looked at then.

## Phase 2 candidates (behind a decision gate)

Not planned. Only considered after real usage of the released app, by an explicit owner decision recorded here:
LLM features, server sync and accounts, subscription, calorie intake, units setting, GPX export, HealthKit / Health Connect.

## Workflow track

Goal: the way of working built in this project becomes an installable Claude Code plugin that can be used on another project.

### W1 Neutral workflow (epic `neutral-workflow`)
Plan: `docs/epics/neutral-workflow.md`. Done: merged as PR #639 (merge commit `693cd03e`), Tier 2 check passed on 2026-12-16.
- [x] Skills, agents and scripts are project-neutral; project settings live in `config/workflow/`; project knowledge in `project-profile` and `project-review`.
- [x] Verification is as strong as before or stronger (plan table V1 to V9 all met).
- [x] The second-project test passes in a temporary folder on this machine.
- [x] Final report states the time saved and the time the three new permanent gate steps add.

### W2 Follow-ups after W1
Queue entries run in batches by owner decision; the rest wait for the owner's go.
- [x] `plan-states-gate-step-cost` (PR #645)
- [x] `epic-check-accepts-named-protected-folders` (PR #674)
- [x] `epic-start-check-script` (PR #676)
- [x] `reviewer-never-skips-the-code` (PR #643)
- [x] `merge-subtask-id-from-older-epic` (PR #672)
- [x] Epic plan template gets the link lines: roadmap step, board records, design ids (PR #649).
- [x] This roadmap is in the repo (PR #641) and read by the agent first for a step's task or epic (PR #650).
- [x] A step starts only when the owner names it; its board records come in the design's PR; links run both ways and a check fails a broken link (PRs #648, #649, #651).

### W3 Release skill
Built and tested during the first real release (P9a), not before.
- [ ] A skill that makes a releasable version of the app ("build me a releasable version") exists and was used to make the first real release.
- [ ] It lists the human steps it cannot do.

### W4 Plugin extraction
After the first release.
- [ ] Skills, agents, hooks, scripts and epic orchestration are packaged as a plugin installable from a Git repository.
- [ ] The gate is split into a neutral core and per-project config.
- [ ] The tooling self-test list (`scripts/checks/self-tests.list`) and the gate-wiring table (`scripts/checks/gate-wiring.sh`) become project data.
- [ ] Guard hooks work for plugin agents (filtered by agent name); the reviewer name is checked after the rename to `<plugin>:pr-reviewer`.
- [ ] The list of human steps after install is written: trust the plugin, auto-mode allowance in the owner's own settings, permission rules, CODEOWNERS, branch protection and required checks, CI secrets, restart and test the guards.

### W5 Import skill
- [ ] A skill that sets up a new project with the workflow and lists every human step in order.

### W6 Plugin test on another project
- [ ] The plugin and the import skill are used on a second, real project and the result is recorded here, with what had to be fixed.

### W7 Standing: workflow review
- [ ] Every task and epic report ends with a Workflow review; proposals become queue entries only after the owner says yes. (Rule in place since PR #638.)

## Owner's own items

- Create the Google Play Developer account (early; identity verification).
- Physical Android phone (Android 10 or newer): needed for Play account verification, real-device checks and the 3D ride test.
- Find 12 closed-test testers when P9b starts.
- Decide the EU trader declaration and a non-home address if trader.
- Approve the privacy policy text.
