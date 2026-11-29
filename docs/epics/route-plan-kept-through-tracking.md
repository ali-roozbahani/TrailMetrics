# Plan: the Route screen's plan survives tracking and process death

- **Slug:** route-plan-kept-through-tracking (board record of the same name)
- **Status:** proposed for the owner's approval; nothing is built until it is approved.
- **Asked:** owner, 2026-11-29: persist the Route screen's selection (activity type, pins, generated route, start
  point) in the database on both platforms, so it is not lost when the process dies; a new Room table and a schema
  change were approved in principle, the design needs approval.

## What the code does today (read before the design)

The selection is already persisted, on both platforms, since #250 (owner's task 60, 2026-11):

- `domain`: `RouteDraftStore` (`save`, `load`, `clear`), `StoredRouteDraft` (start point, waypoints in order,
  generated route with its points and distance, activity type), `RouteDraftSaver` (writes off the caller's thread,
  one in flight, latest wins; a clear is queued like a save, so an earlier save never lands after it) and
  `RouteDraftKeeper` (restores once; a user change made before the restore wins over it).
- `data`: Room table `tbl_route_draft` (`RouteDraftEntity`, one row, id 1: start latitude and longitude, the
  waypoints as one list column, the generated route's points and distance, the activity type), database version 5,
  `RouteDraftStoreImpl` on the I/O dispatcher (tm-robustness D8).
- Both `RouteViewModel`s restore the stored plan once at creation, save after every change of start point,
  waypoints, route or activity type, and clear on Reset.
- **The gap:** both also clear the stored plan when Start Tracking navigates to the Tracking screen ("the plan is
  used up; the screen keeps showing it"; Android `RouteViewModel.startTracking`, iOS `RouteViewModel`). That was
  the owner's decision for task 60. So during and after tracking the screen shows the plan from memory, but the
  database has none: any process death after Start (the Live Activity's Stop with the app killed, an OS kill, a
  relaunch) brings back an empty Route screen. This is what the owner saw.

## Proposed design (for approval)

1. **No new table, no schema change, no migration.** `tbl_route_draft` already holds every field the decision
   names, the generated line included (a restore needs no network). The database stays at version 5, so no
   migration test is needed; Room's schema check in the gate (`data/schemas/`) shows the schema unchanged. If the
   owner still wants the pins in a table of their own (one row per pin instead of a list column), that is a
   version 6 with a migration and a migration test over existing route-draft and session rows; I do not
   recommend it: the plan is written and read whole, never queried by pin, and the list column is already tested.
2. **The stored plan mirrors the screen's plan in memory.** It is written as today (after each change, off the main
   thread, latest wins; no separate debounce: one write in flight and the latest wins already coalesces a burst).
   It is cleared only when the screen's plan is cleared:
   - Reset: cleared, as today.
   - **Start Tracking: no longer cleared** (changes the owner's task-60 decision): the screen keeps showing the plan,
     so the store keeps it too.
   - Stop (in-app, Stop & Exit, the Live Activity's Stop, Android's notification Stop): untouched; the discard
     deletes the tracking session, not the plan, and the Route screen below still shows it.
   - Finish (a saved recording): untouched. In memory the Tracking screen pops back to the Route screen, which still
     shows the plan (it only changes on the user's edit or Reset), so the store keeps it as well.
   - The finish card's Discard (queue entry `finish-card-discard-leaves-screen`): untouched, as Stop.
3. **Restore order.** The Route screen restores the plan once at creation, as today. The tracking session store and
   its offer are separate and unchanged: when a saved session is offered, the Tracking screen is pushed on top of
   the Route screen, which restores the plan from this record underneath, so Back (or the session's end) shows it.
   A plan restored after the user already changed something is dropped (`RouteDraftKeeper`), as today.
4. **Restore timing and cold start.** The restore stays asynchronous at the screen's creation (a Room read on the
   I/O dispatcher; never on the main thread, tm-robustness C1/D9): the first frame shows the map without the plan
   for the length of one read, then the plan. Making it block the first frame would put a database open and read
   before the first draw, against the iOS cold-start baseline (1002 ms) and C1. The build entry measures the iOS
   cold start before and after with `docs/performance/ios-cold-start.md` (the change adds no read: the same read
   now finds a row more often) and reports it.
5. **Location data stays local.** Nothing new leaves the device: no network, and no Crashlytics key or log carries
   a coordinate (tm-robustness E5). The saver logs a failed read or write with the exception's text through
   `Logger.debug`, which writes to the device log only (`Log.d`, `NSLog`), never to Crashlytics; unchanged.

## Edge cases

- **Failed read:** the screen starts empty, the failure is logged, the row is kept for the next start (the owner's
  E4 exception of #250, unchanged).
- **Corrupt or empty row:** a row whose list column cannot be decoded fails the read (as above); an empty plan is
  never stored (`StoredRouteDraft.isEmpty` clears instead).
- **Process killed mid-write:** a write is one Room upsert of one row in a transaction: the row is the old plan or
  the new one, never a mix.
- **A route generated while offline:** none can be generated offline (it needs the directions request); a route
  generated earlier is stored and restored with no request.
- **A plan restored while a saved session is offered:** both are restored; the Tracking screen is on top (above).
- **Start Tracking with a plan, then the user edits the plan after the session:** the edit saves over it, as any edit.

## Test plan

- `domain`: none new (`RouteDraftSaver`, `RouteDraftKeeper` unchanged).
- Android, `feature-route` (`RouteViewModelDraftTest`): "Start Tracking clears the stored plan and keeps the plan
  on screen" becomes "Start Tracking keeps the stored plan" (red first on today's code); a Start that asks for the
  profile keeps it (unchanged); Reset still clears.
- iOS, Route package (`RouteViewModelDraftTests`): `test_startTracking_clearsStoredPlanAndKeepsPlanOnScreen`
  becomes `test_startTracking_keepsStoredPlanAndPlanOnScreen` (red first).
- Room: `RouteDraftStoreImpl` tests unchanged (no schema change); the gate's schema check shows version 5 unchanged.
- UI, iOS: a terminated-and-relaunched test under the D5 exception approved on 2026-11-27 (`xcuitest-rules.md`):
  generate a route, Start Tracking, terminate, relaunch without arguments on the production stores (the Room-store
  seam of #416, extended to keep the route-draft table for the relaunch), and see the Route screen with its route
  and pins (and, with a stored session, the offered Tracking screen on top). This needs a seam scenario that keeps
  the route-draft table on the Room store, like `RoomStoredSession` does for the session table.
- UI, Android: a process-death test, host-driven (owner decision of 2026-11-29): `ProcessDeathPlanPhase1Test` seeds
  the plan and taps Start Tracking, the host force-stops the app, `ProcessDeathPlanPhase2Test` sees the Route screen
  show the plan (`scripts/android-ui-tests.sh`, `tm-testing`, "Rules for `androidTest`").
- The existing tests that pin the clear at Start Tracking (above) are the only ones; searched with
  `grep -rn "used up\|clearsStoredPlan\|clears the stored plan" androidApp iosApp`.

## Split into queue entries (after approval)

1. `route-plan-kept-on-start-tracking` (agent): both `RouteViewModel`s stop clearing at Start Tracking; the two
   unit tests above, red first; the comments and the `domain` doc of `RouteDraftStore` ("until the plan is reset or
   used to start tracking") follow; the iOS cold start measured before and after.
2. `route-plan-relaunch-ui-tests` (agent, after 1): the iOS seam scenario on the Room store for the route-draft
   table and the terminate-and-relaunch UI test; the Android process-death test.

If the owner chooses the table of pins instead (design point 1), entry 1 gets a third part first: the version 6
entity, the migration and its migration test, a `kind owner` entry because it changes the Room schema.
