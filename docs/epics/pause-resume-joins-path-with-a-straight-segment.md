# Plan: a Pause splits the recorded path into segments, on both maps and in the saved history

- **Slug:** pause-resume-joins-path-with-a-straight-segment (board record of the same name, Order 540)
- **Status:** done. Was: approved by the owner on 2026-12-01 with Q1 to Q6 answered as recommended. Built as #461 (PR 1),
  #462 (PR 3), #463 (PR 4), #464 (PR 5), #465 (PR 2) and the PR that set this line (PR 6), whose descriptions say what
  differs from section 5: the queue pushes the owner's PRs after the agent's, so PR 2 came after PRs 3 to 5, and the
  move of `FakeGoogleMap` with a History map test left PR 4 for a follow-up PR of its own (protected build files).
  PR 6 deleted the board record.
- **Asked:** owner, 2026-12-01: write the plan for the record; product rule decided the same day (below).
- **How it runs:** as an ordered chain of ordinary PRs against `main` through the local PR queue, not as an integration
  branch (`epic-orchestration`, "Epic or single task?": "a chain of ordinary PRs against `main`"). The owner asked for PRs that
  each leave the app, both platforms and the stored data working on their own, and that is a chain's property. Open question
  Q6 asks the owner to confirm this.
- **Goal:** after a Pause and a Resume, no line joins the last point before the Pause to the first point after the Resume:
  not on the live tracking map, not in the History details map, not in the map snapshot saved with the activity, on Android
  and iOS, and also after a session is restored from storage and resumed.
- **Out of scope:** the distance and time rules (the jump is already not counted and stays so); any marker or styling at a
  gap (Q3); re-drawing activities and snapshots saved before this change (Q1); the cost of the path copy per fix (board record
  `tracking-location-update-path-cost`); the history list query (board record `history-query-index-and-columns`).

## The owner's rule (2026-12-01)

1. Every Pause ends the current segment, and the first location after the Resume starts a new segment.
2. Each segment has its own points. A trip with several pauses has several segments, with no upper limit.
3. The distance between two segments is not counted (it already is not, via `awaitingFirstFixAfterResume`; that stays), and
   nothing is drawn between two segments, on either map and in the saved history.
4. A restored session (it comes back Paused, and its Resume continues from the last stored point) follows the same rule: no
   chord between the stored points and the first point after that Resume.

## 1. What the code does today (each claim of the record checked on `main` at 2732066f)

### The record's claims

| Claim | Checked | Where |
|---|---|---|
| The path is a plain `List<Coordinates>` with no gap marker | true | `TrackingMetrics.path` (`domain/.../model/TrackingMetrics.kt`); `ActivityRecord.actualPath` (`domain/.../model/ActivityRecord.kt`) |
| The first fix after a Resume adds no distance | true | `handleResume` sets `awaitingFirstFixAfterResume = true`; `handleLocationReceived` uses `0.0` instead of `path.last().distanceTo(fix)` while it is set and clears it (`domain/.../usecase/UpdateTrackingStateUseCase.kt`) |
| ... but the fix is still appended to the same list | true | `path = currentState.metrics.path + newEvent.coordinates` in `handleLocationReceived` |
| Android draws the path as one `Polyline` | true | `RoutePolyline(points = state.recordedPathToDraw)` in `TrackingScreen.kt`; `RoutePolyline` is one maps-compose `Polyline` (`androidApp/core-ui/.../map/RoutePolyline.kt`) |
| iOS draws it as one `GMSPolyline` | true | `TrackingMapView.update(&coordinator.recordedLine, to: content.recordedLine, ...)`; `recordedPathToDraw` is in `TrackingMapPlan.swift` (the record names `TrackingMapView.swift`; the function lives next to it) |
| The saved activity keeps the same list | true | `SaveActivityUseCase`: `actualPath = metrics.path` |
| A restored session adds one more chord | true | `restoredState` turns a stored Tracking or Paused session into Paused (`TrackingSessionManager.kt`); `awaitingFirstFixAfterResume` is not stored, and the Resume sets it again, so the distance is right and the line is not |

Not in the record: Android also has a `recordedPathToDraw` (`TrackingScreenState` in `TrackingViewModel.kt`), the twin of the iOS
function (`TrackingMapPlan.swift` says it follows "the same rules as Android's `recordedPathToDraw` and `cameraPlanFor`").

### Every place that reads or stores the recorded path

Found by searching `domain`, `data`, `core`, `shared`, `shared-uitest`, `androidApp` and `iosApp` (Kotlin and Swift) for `path`,
`actualPath`, `recordedPath`, `currentPath`, `GMSPolyline`, `GMSMutablePath` and `RoutePolyline(`, then reading each hit; file
paths, snapshot paths and navigation paths were set aside. What each reader needs decides what it gets after the change
(section 2): **flat** (all points in order), **first**, **last**, or **segments**.

| # | Place | What it does with the path | Needs |
|---|---|---|---|
| 1 | `domain` `UpdateTrackingStateUseCase.handleStart` | path = `[startPoint]` | writes |
| 2 | `domain` `UpdateTrackingStateUseCase.handleLocationReceived` | distance from `path.last()` to the fix; appends the fix | last; writes |
| 3 | `domain` `UpdateTrackingStateUseCase.handleResume` | sets `awaitingFirstFixAfterResume` | (the segment marker) |
| 4 | `domain` `SaveActivityUseCase` | copies `metrics.path` to `ActivityRecord.actualPath` | flat + segments |
| 5 | `domain` `TrackingSessionManager` | `persist` saves the whole state; `restoredState` restores it; the comment "the path is cumulative" (conflation) | whole metrics |
| 6 | `domain` `TrackingSessionStore` / `StoredTrackingSession` | carries the state, so the path | whole metrics |
| 7 | `data` `TrackingSessionStoreImpl.save` / `load` | `trackingSessionDao.save(entity, path = metrics.path)`; `load` rebuilds `path` from the point rows | flat + segments |
| 8 | `data` `TrackingSessionDao.save` | writes only the points that are not stored yet, when the stored ones are a prefix (count and last point) | flat |
| 9 | `data` `TrackingSessionPointEntity` (`tbl_tracking_session_points`) | one row per point: `sessionId`, `sequence`, `latitude`, `longitude` | stores flat |
| 10 | `data` `ActivityEntity.actualPath` (`tbl_activities`), `Converters` (JSON `List<Coordinates>`), `ActivityMapper` | the saved activity's path as one JSON TEXT column | stores flat |
| 11 | Android `TrackingScreenState.currentPath` / `recordedPathToDraw` / `traveledSegmentToDraw` (`feature-tracking/.../TrackingViewModel.kt`) | the line drawn (2+ points), and the planned route's traveled part drawn only while no recorded line is | segments |
| 12 | Android `cameraPlanFor` and the camera effect in `TrackingScreen.kt` | fit all points once for a restored session; else follow `path.last()` | flat, last |
| 13 | Android `TrackingScreen.kt` map content | `RoutePolyline(points = state.recordedPathToDraw)` | segments |
| 14 | Android `TrackingScreen.kt` Finish: `map.snapshot { }` then `saveSnapshotToFile` (`feature-tracking/.../util/MapSnapshotSaver.kt`) | a bitmap of the map as drawn | (follows the drawing) |
| 15 | Android `DetailsScreen.kt` (`feature-history`) | camera bounds from `actualPath`; `RoutePolyline(points = activity.actualPath)`; start marker = planned first or `actualPath.firstOrNull()` | flat, segments, first |
| 16 | Android `HistoryScreen.kt` | `actualPath` only in its previews; the list shows the snapshot image | (preview data) |
| 17 | Android `SavedSessionOfferViewModel.offerFor` (`androidApp/app`) | start point of the offered route = `metrics.path.firstOrNull()` | first |
| 18 | Android `TrackingViewModel` | no direct reader: it passes `metrics` to `SaveActivityUseCase`; the screen state reads it (row 11) | - |
| 19 | iOS `TrackingViewModel+SessionState.swift` | `currentPath`, `recordedPath` (Finished included) = `metrics.path` | flat, segments |
| 20 | iOS `TrackingView.swift` | passes `recordedPath` to the map; marker = `recordedPath.last` | segments, last |
| 21 | iOS `TrackingMapPlan.swift` | `recordedPathToDraw`, `traveledSegmentToDraw`, `cameraPlan(for:)`, `TrackingMapContent.recordedLine`, `TrackingMapChanges.redrawsRecordedLine` | segments, flat |
| 22 | iOS `TrackingMapView.swift` | one `GMSPolyline` (`coordinator.recordedLine`); camera bounds from `recordedPath` | segments, flat |
| 23 | iOS `MapSnapshotSaver.swift` (`renderMapSnapshot`, `drawHierarchy`) | an image of the map view as drawn | (follows the drawing) |
| 24 | iOS `SavedSessionOffer.swift` | start point = `metrics.path.first` | first |
| 25 | iOS `DetailsMapView.swift` / `DetailsView.swift` (History) | bounds and first point from `actualPath`; one `GMSPolyline` of `actualPath` | flat, segments, first |
| 26 | `shared-uitest` `UiTestFixtures.kt` | builds an `ActivityRecord` (`actualPath`) and a `TrackingMetrics` (`path`) for the iOS UI-test seam | constructs |
| 27 | Tests and fixtures that construct the types: 28 Kotlin files build `TrackingMetrics`, 9 build `ActivityRecord`; in Swift `TrackingFixtures.swift` and `ActivityRecord+Fixture.swift` | constructs |

Checked and **not** a reader of the recorded path: `RouteMapView.swift` and `RouteMapPlan.swift` (iOS) and `RouteScreen.kt`
(Android) draw the generated route only; `RouteCompletionTracker` and `calculateRouteProgress` use the current fix and the planned
route (`RouteProgress.traveledSegment` is part of the plan, not the recorded path); `TrackingControls`, `ShownSpeed`,
`TrackingMetricsUseCase` (calories from average speed and time), the Live Activity and the Android notification read no path.
There is **no elevation** anywhere: `Coordinates` has latitude and longitude only, and the only "elevation" hits are Compose shadows.

## 2. The domain model

### Representation (recommended): the flat list stays, a list of segment starts is added

```kotlin
data class TrackingMetrics(
    ...,
    val path: List<Coordinates>,                 // unchanged: every point, in recorded order
    /** Indexes into [path] where a segment begins, after the first (which begins at 0). Strictly increasing, each in 1..path.lastIndex. */
    val pathSegmentStarts: List<Int> = emptyList(),
    val awaitingFirstFixAfterResume: Boolean = false,
) {
    /** [path] cut at [pathSegmentStarts]; never an empty segment. */
    val pathSegments: List<List<Coordinates>>
    /** The segments a map draws: those of two or more points. */
    val pathSegmentsToDraw: List<List<Coordinates>>
}

data class ActivityRecord(..., val actualPath: List<Coordinates>, val actualPathSegmentStarts: List<Int> = emptyList(), ...) {
    val actualPathSegments: List<List<Coordinates>>
    val actualPathSegmentsToDraw: List<List<Coordinates>>
}
```

The cutting is one pure function in `domain` (`segmentsOf(points, starts)`, provisional name), used by both types and tested once.
It ignores a start that is not strictly greater than the one before it or not inside `1..points.lastIndex`. Such a start is
dropped, never thrown on: a value read from storage can then never crash a restore or the History screen (`tm-robustness`).
The "two or more points" rule moves from the two platforms (`recordedPathToDraw` in Kotlin and Swift) into `domain`, once
(`tm-kmp-shared`, "Where logic lives").

Why this and not `List<List<Coordinates>>` in place of `path`:

- Every reader that needs the flat list, the first or the last point (rows 2, 4, 5, 7, 8, 12, 15, 17, 19, 20, 22, 24, 25) keeps
  reading `path` / `actualPath` unchanged. Only the drawing (rows 11, 13, 21, 22, 25) moves to the segments.
- It is the stored form 1:1 (section 4). The session's point rows and the activity's JSON column stay as they are, and only the
  list of starts is added. Nothing is converted between nested and flat on each fix.
- The default `emptyList()` means "one segment", which is exactly what every existing activity and session is. The 37 Kotlin files
  that construct the types compile unchanged. Only the two Swift fixtures add the argument, because Swift sees no Kotlin default
  arguments (SKIE's default-argument feature is not turned on in `shared/build.gradle.kts`).
- The append per fix costs what it costs today (one list copy). A nested list would copy the last segment and the outer list.

The cost of this choice is an invariant (increasing, in range) that a nested list would have for free. It is held by the one
function that creates starts (below) and by the sanitising cut on read, and both are tested.

### Where a segment starts: the first fix after a Resume

`handleLocationReceived`, while `awaitingFirstFixAfterResume` is true and the path is not empty, appends the fix and adds
`path.size` (the fix's index) to `pathSegmentStarts`. Nothing else changes: `handleResume` already sets the flag, `handlePause`
and `handleStop` do not touch the path. This is the owner's rule in a form that cannot create an empty segment. A Pause "ends" the
segment in the sense that the next point goes into a new one. The new one exists only once it has a point, so a Pause with no fix
after its Resume leaves no trace. A restored session gets the same rule for free: it comes back Paused, its Resume sets the flag,
and its first fix starts a segment after the stored points (rule 4).

### Every user of the old flat path

| User | Needs | After the change |
|---|---|---|
| Distance (`handleLocationReceived`) | the last point, and whether a jump is a Resume's | unchanged: `path.last()` and `awaitingFirstFixAfterResume`; written defensively as `path.lastOrNull()` so a Tracking state with an empty path (not reachable today: Start always adds one point, a restore comes back Paused) adds no distance instead of throwing |
| Elevation | - | none exists |
| Calories (`CalorieCalculator`, via `TrackingMetricsUseCase` and `SaveActivityUseCase`) | average speed, time, weight | unchanged, no path |
| Average and shown speed (`averageSpeedMetersPerSecond`, `shownSpeed`) | distance and time | unchanged |
| Route completion (`RouteCompletionTracker`, `calculateRouteProgress`, the manager's `observeLocation`) | the current fix and the planned route | unchanged; it never read the recorded path. The test `the completing fix is the last point of the path` stays true (flat `path.last()`) |
| Camera (Android `cameraPlanFor`, iOS `cameraPlan(for:)`, both fits) | the flat list (size, bounds) and the last point | unchanged: still `path`. A restored session is fitted to all its points, gaps included |
| Current-location marker (iOS `recordedPath.last`) | last | unchanged |
| Saved-session offer (both platforms) | first | unchanged: `path.first` |
| History details start marker and bounds (both) | first, flat | unchanged: `actualPath` |
| The drawn line (live map, details map, so also the snapshot) | segments | `pathSegmentsToDraw` / `actualPathSegmentsToDraw` |
| The planned route's traveled part (`traveledSegmentToDraw`, both) | "is a recorded line drawn" | becomes "is any segment drawn" (`pathSegmentsToDraw.isNotEmpty()`), the same meaning as today |
| `SaveActivityUseCase` | flat + starts | copies both |
| Session store (`TrackingSessionStoreImpl`) | flat + starts | saves and loads both (section 4) |

## 3. Edge cases (expected result, and the test that pins it)

Test names are provisional; each is a `kotlin.test` case in `UpdateTrackingStateUseCaseTest` (or the test of the cutting
function, `PathSegmentsTest`), run on the JVM and the iOS simulator by `allTests`, unless named otherwise.

| Case | Expected | Test |
|---|---|---|
| Pause and Resume with no location between them | no new segment; the next fix starts one | `pause and resume with no fix between them create no segment` (Pause, Resume, Pause, Resume, then one fix: one start, at that fix) |
| A segment with one point | kept in `pathSegments`, not in `pathSegmentsToDraw`; no line, no crash on either map | `a one-point segment is kept but not drawn` (`PathSegmentsTest`); Android `TrackingScreenSnapshotTest`: `a one-point segment after a resume adds no polyline`; iOS `TrackingMapPlanTests`: `test_segmentsToDraw_withAOnePointSegment_drawsOnlyTheOthers` |
| Several pauses in a row | one segment per Resume that got a fix; Pause on Paused stays ignored | `three pauses with fixes give four segments` and `a second pause while paused changes nothing` |
| Pause right after the first fix | segments `[[start, fix1], [fix2, ...]]` | `a pause after the first fix keeps the start and the fix in the first segment` |
| Pause right after Start, before any fix | `[[start], [fix1, ...]]`: the first segment has one point and is not drawn | `a pause before the first fix leaves a one-point first segment` |
| A Resume when the path is empty (a stored session with no points) | the fix becomes the path's only point, no start recorded (a start at 0 is never stored) and no distance | `the first fix after a resume on an empty path starts the path without a segment start` |
| A finished activity whose last segment is open (Stop while Tracking, or Stop right after a Resume with no fix) | the last segment ends at the last point; no empty segment; Stop after Resume without a fix adds nothing | `stop right after a resume adds no segment`; `SaveActivityUseCaseTest`: `the saved record keeps the path and its segment starts` |
| A restored session | stored starts come back; its Resume's first fix starts a new segment | `TrackingSessionManagerPersistenceTest`: `a restored session's resume starts a new segment at its first fix` |
| Bad starts read from storage (not increasing, 0, past the end) | dropped, the rest kept, no throw | `PathSegmentsTest`: `starts that are not increasing or out of range are ignored` |
| Distance across a gap | not counted (unchanged) | the existing `first location after resume adds no distance for the jump made during the pause` and `every resume skips the distance of its own first location`, kept |

## 4. Storage

Two TEXT columns are added, nothing is rewritten, and the existing points stay where they are.

- `tbl_activities.actualPathSegmentStarts TEXT NOT NULL DEFAULT '[]'`: the activity's starts as a JSON list of integers.
- `tbl_tracking_session.pathSegmentStarts TEXT NOT NULL DEFAULT '[]'`: the in-progress session's starts. It lives on the session row,
  which is upserted on every save anyway. The point rows (`tbl_tracking_session_points`) and the prefix-append logic of
  `TrackingSessionDao.save` stay as they are, because segments only ever append.
- `Converters` gets `List<Int>` <-> JSON (`[]`, `[3,7]`), pinned in `ConvertersTest` like the coordinate list.
- The entities declare the same default (`@ColumnInfo(defaultValue = "'[]'")`, exact quoting as Room exports it), so the migrated
  table matches the exported schema. A mismatch fails Room's validation when the database opens, which the migration case below
  would show.
- **Version 5 -> 6**, `MIGRATION_5_6` with the two `ALTER TABLE ... ADD COLUMN`, in the pattern of `MIGRATION_2_3`. It follows
  `tm-kmp-shared`, `room-schema.md` steps 1 to 5: bump `@Database` and `CURRENT_DATABASE_VERSION`, commit the exported `6.json`,
  add the frozen fixture `databaseVersion5` to `FrozenDatabaseVersions.kt` (it is missing: the file has versions 1 to 4), and add
  the case.

**What existing data becomes.** Every activity and every stored session from before has the default `[]`, so one segment, its
points unchanged. That is the owner's expectation. No row is rewritten, which keeps the migration outside rule 6 of `room-schema.md`
(a destructive step or a row rewrite is the owner's decision). Converting `actualPath` in place to a nested JSON list would be such
a rewrite, and is not proposed. A session stored by the old version and resumed after the update gets its new segment at the first
fix after that Resume, like any restored session (rule 4).

**The migration test** (`TrailMetricsMigrationTest`, run on the Android host and the iOS simulator):
`MIGRATION_5_6 keeps every row and gives every activity and the stored session one segment`. It writes the frozen version 5 (an
activity with a three-point path, one with an empty path, a Paused session with points and a plan, a route draft), opens it through
the app's pipeline, and asserts:

- every row is equal to the fixture's;
- `actualPathSegmentStarts` and `pathSegmentStarts` read `[]`;
- `ActivityRecord.actualPathSegments` of the mapped activity is one segment equal to the old path, and the empty path gives no segment;
- `TrackingSessionStoreImpl.load()` gives a session with `pathSegments` equal to one segment of the stored points;
- a session saved after the migration with two segments loads with two;
- `user_version` is 6.

The existing case `the app's migrations lead from version 1 to the current version without a gap` covers the chain from version 1.

**An older app version reading a new database.** The version-5 app opens a version-6 file only on a downgrade. Room then finds no
migration from 6 to 5 and refuses to open the database: an exception at the first query, at every start, until the app is
reinstalled. No main source set sets a destructive fallback, and `check-room-schema.sh` rule (e) forbids one. The same was already
true of every earlier bump (2 to 5). How a downgrade could happen:

- **Android, Play:** Play does not install a lower `versionCode`.
- **Android, `adb install -d`:** a developer's own action.
- **Android, Auto Backup** (`allowBackup="true"`): it restores a backup only into an app whose `versionCode` is at least the backup's,
  because the manifest does not set `restoreAnyVersion`.
- **iOS, App Store:** never downgrades.
- **iOS, TestFlight:** a tester can install an older build. That build would hit the same refusal (Q5).

The design keeps the flat path complete in its old column, so a future downgrade policy, if the owner ever wants one, keeps every
point and loses only the gaps.

## 5. The PRs, in order

Each PR is a queue entry, pushed only after the one before it is merged (`tm-agent-loop`, section 9). **Owner** marks a PR the owner
merges: it touches a protected path (`.github/CODEOWNERS`, checked with `scripts/check-protected-paths.sh --files`) or the Room schema.
PRs 1, 3, 4 and 5 touch no protected path, as planned; each is checked again at its build.

| PR | Branch | What | Leaves working | Owner? |
|---|---|---|---|---|
| 1 | `feature/path-segments-domain` | `domain`: `pathSegmentStarts` / `actualPathSegmentStarts` (default empty), the cutting function and `...SegmentsToDraw`, the start recorded at the first fix after a Resume, `lastOrNull` in the distance step, `SaveActivityUseCase` copies the starts; the two Swift fixtures get the argument | everything as today on screen. A live session now carries segments in memory, while storage still drops them (a restored session or a saved activity is one segment, as today), and the maps still draw `path` | no |
| 2 | `feature/path-segments-storage` | `data`: database 5 -> 6, `MIGRATION_5_6`, `6.json`, `databaseVersion5` fixture and the migration case, the two entity columns, the `List<Int>` converter, `ActivityMapper`, `TrackingSessionStoreImpl` save/load of the starts | segments survive process death and are saved with the activity. Old data reads as one segment. The maps still draw one line | **owner** (`data/schemas/`, `Migrations.kt`, `TrailMetricsDatabase.kt`, `Converters.kt`) |
| 3 | `feature/path-segments-android-tracking` | Android live map: `RoutePolylines(segments, color)` in `core-ui` (one `Polyline` per segment, `key`ed by index so a closed segment is not rebuilt), `TrackingScreenState.recordedSegmentsToDraw` (from `domain`'s `pathSegmentsToDraw`) in place of `recordedPathToDraw`, `traveledSegmentToDraw` on "any segment drawn"; the Finish snapshot follows | Android live map and its snapshot show the gaps | no |
| 4 | `feature/path-segments-android-history` | Android `DetailsScreen`: one line per `actualPathSegmentsToDraw`; `FakeGoogleMap` and `ShadowMapView` move from `feature-tracking`'s tests to `androidApp/core-testing` so `feature-history` can assert the polylines (a move, no change) | Android history shows the gaps | no |
| 5 | `feature/path-segments-ios-tracking` | iOS live map: `TrackingMapContent.recordedLines: [[Coordinates]]` from `pathSegmentsToDraw`, `TrackingMapChanges` per segment (a segment whose points differ is redrawn, a segment gone is removed), `TrackingMapView` keeps `[GMSPolyline]`; Swift `recordedPathToDraw` is removed in favour of the domain rule; the Finish snapshot follows | iOS live map and its snapshot show the gaps | no |
| 6 | `feature/path-segments-ios-history` | iOS `DetailsMapView`: one `GMSPolyline` per `actualPathSegmentsToDraw`, its line list built by a small pure function (`detailsMapLines`, provisional) so `HistoryTests` can test it; deletes the board record in its own commit (`Board: -pause-resume-joins-path-with-a-straight-segment`) and sets this plan's `Status` to `done` | the record's Done when is met on both platforms | **owner** (this plan's file is under `/docs/epics/`) |

PRs 3 to 6 need only PR 1 to compile. They come after PR 2 so that, once a map draws segments, a restored session and a saved
activity already have them. If the owner prefers not to hold the Android and iOS PRs behind the owner merge of PR 2, they can be
queued before it with no loss of correctness (Q6).

Each PR does the "Docs follow the code you changed" sweep for the names it changes. Known hits: `TrackingMapPlan.swift`'s header
(it names Android's `recordedPathToDraw`) and the `TrackingMetrics` KDoc of `awaitingFirstFixAfterResume` (it now also marks a
segment start). No skill, `LEARNINGS.md` or doc outside this plan names `recordedPathToDraw` or `awaitingFirstFixAfterResume`
(searched 2026-12-01).

## 6. Tests per PR, and what needs a device or a simulator

The gate runs every test of the touched platforms: `allTests` (JVM and iOS simulator for `domain` and `data`), the Android unit
tests (Robolectric where the module uses it), the Swift package tests on the pinned simulator, and the full UI suites of the touched
platforms (Android AVD, iOS simulator; `scripts/classify-changes.sh --ui-scope`). No test below needs a physical device.

| PR | New or changed tests (names provisional) | Runs on |
|---|---|---|
| 1 | `UpdateTrackingStateUseCaseTest`: the edge cases of section 3; `first location after resume adds no distance for the jump made during the pause` also asserts `pathSegmentStarts == [1]`. New `PathSegmentsTest` (the cut, the sanitising, `...ToDraw`). `SaveActivityUseCaseTest`: `the saved record keeps the path and its segment starts`. `TrackingSessionManagerPersistenceTest`: `a restored session's resume starts a new segment at its first fix` (in-memory fake store; it proves the domain half of rule 4) | JVM + iOS simulator (`allTests`); the iOS build for the two Swift fixtures |
| 2 | `TrailMetricsMigrationTest`: `MIGRATION_5_6 ...` (section 4); `ConvertersTest`: `fromIntList writes the pinned stored form`, `toIntList reads the pinned stored form`; `TrackingSessionStoreImplTest`: `segment starts come back with the session`, `a session saved without starts loads as one segment`, `a new session replaces the stored starts`; `ActivityHistoryRepositoryImplTest`: `an activity's segment starts come back` | Android host + iOS simulator (the migration harness runs on both) |
| 3 | `TrackingScreenStateTest`: the `recordedPathToDraw` cases become `recordedSegmentsToDraw` cases (one segment, two segments, one-point segment, restored and finished); `traveledSegmentToDraw ...` cases kept, plus `traveledSegmentToDraw is empty once any segment is drawn`. `TrackingScreenSnapshotTest` (Robolectric, `FakeGoogleMap`): `a resumed session draws one polyline per segment and none between them`, `a restored session resumed draws its stored points and the new segment apart`, `a one-point segment after a resume adds no polyline` | JVM (Robolectric); Android UI suite on the AVD (gate) |
| 4 | `feature-history`: `DetailsScreenMapTest` (provisional, Robolectric with the moved `FakeGoogleMap`): `an activity with two segments draws two polylines`, `an activity stored before segments draws one`, `a one-point segment draws nothing` | JVM (Robolectric); Android UI suite on the AVD |
| 5 | `TrackingMapPlanTests`: `test_recordedPathToDraw_*` become `test_recordedLines_*` (one, two, one-point, empty); `TrackingMapChangesTests`: `test_aNewSegment_addsOneLineAndRedrawsNoClosedSegment`, `test_aFixOnTheLastSegment_redrawsOnlyIt`; `TrackingViewModelClearSessionTests`: `test_recordedPath_ofARestoredPausedSession_isTheStoredPath` kept, plus the segments of a restored session | iOS simulator (Swift package tests); iOS UI suite (gate) |
| 6 | `HistoryTests`: `test_detailsMapLines_twoSegments_areTwoLines`, `test_detailsMapLines_oldActivity_isOneLine`, `test_detailsMapLines_onePointSegment_isNoLine` | iOS simulator |

**The map snapshot.** It changes: it is a picture of the map as drawn (Android `GoogleMap.snapshot`, iOS `drawHierarchy` in
`renderMapSnapshot`), taken in the Finished state, which both platforms draw (`currentPath` on Android includes Finished; iOS
`recordedPath` does). After PRs 3 and 5 it shows the gaps, with no change to the snapshot code. How it is checked: the automated
tests pin what is drawn at Finish (Android: `FakeGoogleMap.polylinePoints` in the Finished state; iOS: `TrackingMapContent` in the
Finished state). The pixels of the saved file are a human check: no test renders a real `GoogleMap` or `GMSMapView`, and the iOS UI
tests have no scenario that reaches the snapshot (board record `ios-history-row-snapshot-image-ui-test`; the snapshot request
handling has package tests since queue 5, `MapSnapshotRequestHandlerTests`). `tm-pr-workflow` Tier 2, reason 1.

### The owner's device checks at the end (after PR 6), on each platform (Android device, iPhone)

1. Start a session with no planned route; walk or drive about 200 m; Pause; move about 200 m (around a corner, so a chord would be
   visible); Resume; move 200 m; Pause and Resume once more with no movement between them; move 100 m; Finish.
   - Live map: three lines, no straight line across either gap, and no dot or line where the paused stretch was.
   - The distance shown counts only the three moved stretches.
2. The saved snapshot (the History row's image) shows the same gaps.
3. Open the History entry: the details map shows the same lines with the gaps, and the start marker at the first point.
4. Start a new session; move; Pause; kill the app from the app switcher; reopen. The session is offered or restored Paused, with
   its line. Resume, move about 200 m away, Finish. No line joins the stored part to the new part, live or in History.
5. Same as 4, but kill the app while Tracking, not Paused (it comes back Paused).
6. Open an activity saved before the update: it shows one line, as before (with its old chord, if it had a pause).
7. With a planned route: Start, Pause, Resume at a later point of the route. The gray planned route stays under the recorded
   segments, and the route still completes at its end.

## Responsibilities moved

None. No state, decision, side effect or resource moves between components. The segment start is a new fact recorded by the
component that already handles the Resume's first fix (`UpdateTrackingStateUseCase`), stored by the stores that already store the
path, and drawn by the views that already draw it.

## Existing tests that pin behavior the plan changes

Searched: every test in `domain`, `data`, `androidApp` and `iosApp` whose name or assertions mention a path, a Resume, a restore or
the drawn line (`recordedPathToDraw`, `polylinePoints`, `recordedLine`). The flat `path` keeps all points, so no assertion on `path`
becomes wrong. The tests that change are those that name the drawing rule being replaced:

- Android `TrackingScreenStateTest`: `recordedPathToDraw is empty for an empty path and for a one-point path` and
  `recordedPathToDraw is the path from two points on, also for a restored paused or finished session`. They are rewritten for
  `recordedSegmentsToDraw` (PR 3). `traveledSegmentToDraw is empty once the recorded path is drawn` is kept, with its rule worded as
  "any segment".
- iOS `TrackingMapPlanTests`: `test_recordedPathToDraw_withNoPoint_drawsNothing`, `..._withOnePoint_drawsNothing`,
  `..._withTwoPoints_drawsThem`, `..._withManyPoints_drawsAllOfThem`. They are rewritten for the segment lines (PR 5).
- iOS `TrackingMapChangesTests` (`recordedLine` becomes a list). It is adapted in PR 5: the same cases with one segment.
- Kept unchanged and still true: `UpdateTrackingStateUseCaseTest` (`first location after resume adds no distance ...`, which asserts
  `path == [point1, point2]`), `TrackingSessionManagerPersistenceTest` (`resume after restore starts the location observation and
  the service once`, `a failing store does not stop tracking and a later save succeeds`, both asserting the flat path),
  `TrackingScreenSnapshotTest` (`a live session with no planned route draws the recorded path as a line`, `a restored paused session
  draws its recorded path as a line`: no Resume, one segment), `SavedSessionOfferTests`, `SavedSessionOfferViewModelTest`,
  `TrackingSessionStoreImplTest`, `ConvertersTest`, the four existing migration cases.

## Subtasks with an interim state

None. Every PR leaves `main` working on its own (section 5, "Leaves working"). PR 1's in-memory segments are not lost by an older
storage, only not kept, which is what the app does today.

## Risks

- **Naming.** "Segment" already names the planned route's `traveledSegment` / `remainingSegment`. The new names say `pathSegment`
  everywhere to keep them apart.
- **iOS bridging cost.** `pathSegmentsToDraw` crosses the SKIE bridge as `[[Coordinates]]`, copied per state change like `path` is
  today. It is no worse than today; the per-fix cost is the subject of `tracking-location-update-path-cost`.
- **iOS redraw.** `TrackingMapView` must not rebuild every closed segment's `GMSPolyline` per fix. `TrackingMapChanges` redraws only
  segments whose points changed (tested in PR 5).
- **Room default quoting.** The entity default must match the migration's `DEFAULT '[]'` exactly, or the database fails to open after
  the migration. The migration case catches it on both platforms before merge.
- **`history-query-index-and-columns`** also plans a schema change on `tbl_activities`. Whichever lands second becomes version 7.
  They do not conflict.
- **A TestFlight downgrade** after PR 2 makes the older build fail to open the database (section 4, Q5).

## Open questions for the owner

- **Q1. Activities and snapshots saved before the update keep their chord.** They hold no record of where the pauses were, so they
  cannot be split. *Recommendation:* accept. They show as one line, as today.
- **Q2. A one-point segment** (a Pause before the second fix after a Start or a Resume) is kept in the data but draws nothing.
  *Recommendation:* draw nothing, the same "a line needs two points" rule as today.
- **Q3. A mark at a gap** (a pause icon, a dashed connector, distinct colors per segment). *Recommendation:* none in this plan. The
  rule says nothing is drawn between segments; a mark would be a design task of its own.
- **Q4. The stored form.** Two added columns of segment starts, no row rewritten, versus converting `actualPath` into a nested list
  (a row rewrite: `room-schema.md` rule 6). *Recommendation:* the added columns.
- **Q5. Downgrade.** An older TestFlight build cannot open a version-6 database, as with every earlier bump. *Recommendation:* accept,
  and keep it so (no destructive fallback).
- **Q6. How it runs.** A chain of six PRs through the queue (this plan) versus an epic on an integration branch with one PR at the end.
  Also: PR 2 before the platform PRs (this plan) or after them. *Recommendation:* the chain, with PR 2 second. Each PR leaves the app
  working, and the owner merges PR 2 and PR 6 (plus this plan); the agent merges PRs 1, 3, 4 and 5 when their merge
  conditions hold.

## Definition of done

- PRs 1 to 6 merged. The tests of section 6 are green in the gate of each PR, and `main`'s push run is green after each.
- The owner's device checks above pass on both platforms.
- The board record `pause-resume-joins-path-with-a-straight-segment` is deleted by PR 6, and this plan's `Status` says `done`
  (in PR 6).
