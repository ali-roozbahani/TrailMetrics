---
name: tm-robustness
description: Use for any Kotlin or Swift change in TrailMetrics, with the area skill (tm-android, tm-ios, tm-kmp-shared) — rules that keep the app from crashing, hanging (ANR), losing data or leaking. Covers crashes and ANR, exceptions, dispatchers and threads, process death and lifecycle, memory and leaks, performance and efficiency, each with its enforcement and review severity. Not for module structure (see the Architecture sections of tm-android, tm-ios, tm-kmp-shared) or test code (see tm-testing).
---

# TrailMetrics robustness

Every rule has an id (`C1`, `E1`, ...) that a review finding cites. A rule is one imperative line,
the reason, where the repo already does it (`Example`, or `no example yet`), what enforces it
(`Enforced`) and the highest severity a violation can have in review (`Severity`):

- `blocking`: a violation the reviewer verifies in the files (crash or ANR path, data loss, a
  blocking call on the main thread, a swallowed or unhandled exception, a missing unregister, a
  hard-coded dispatcher in a class, a dependency-rule violation).
- `important`: judgement or suspicion the files cannot prove (performance, SOLID smells, a
  process-death gap that looks likely, a leak risk).

No rule here is a `note`. `Android` and `iOS` mark a rule for one platform; the rest apply to
Kotlin and Swift alike. `reviewer only` means no tool checks it. The detekt rule names are those
of detekt 1.23.8; "plain" detekt is the gate's `detekt` task, which has no type resolution, and "typed"
is `detektTyped`, which the gate and CI also run (see "Mechanical rules").

## Topic files

Rule ids are unchanged: a finding cites the id, and the id is in this file or in the file named here. Read a topic
file when the task or the diff reaches its topic, not before; a reviewer reads it for a diff that touches the topic.

| File | Rules | Read it when |
|---|---|---|
| `SKILL.md` (this file) | C1 to C6, E1 to E6, D1 to D9 | every Kotlin or Swift change |
| `lifecycle-and-permissions.md` | S1, S2, R1, R2, R3, R5, R7 | a change touches an exported component or an `Intent`, a runtime permission, saved or restored state, a service or a Live Activity, a scene phase, or how a flow is collected |
| `memory-and-leaks.md` | M1, M2, M3, M5, M6, M7, M8, M9 | a change adds a non-UI class that creates or keeps a `CoroutineScope` or launches from `init`, or registers a listener, observer, receiver, timer or callback, keeps a `Context`, a closure or a coroutine in a long-lived object, holds an image or a cache, or adds a leak check |
| `performance.md` | P1 to P6, P8, P9 | a change touches a lazy list, composition or `body` work, a per-update or per-tick path, a Room query, location priority or interval, or `@Stable`/`@Immutable` |


## Crashes and ANR

- **C1** No blocking call (file, database, network, `runBlocking`, `Thread.sleep`, heavy
  computation) on the main thread or in a lifecycle callback (`onCreate`, `onReceive`,
  `onStartCommand`, `body`, `init`). Why: the main thread drives input and drawing; 5 s blocked is
  an ANR. Example: `ActivityHistoryRepositoryImpl` (`withContext(ioDispatcher)`). Enforced:
  reviewer only (`runBlocking` has no rule; detekt `SleepInsteadOfDelay`, typed, reports
  `Thread.sleep` inside a suspend function). Severity: blocking.
- **C2** Never `!!`, read a `lateinit` before it is set, or use an unchecked cast or an index on
  external data (network, disk, intent extras, nav arguments); use `checkNotNull(x) { "why" }`,
  `as?`, `getOrNull`. Why: each throws on input you do not control. Example: no `!!` and no
  `lateinit` in production Kotlin. Enforced: detekt `UnsafeCallOnNullableType` (on by default),
  `CastToNullableType` and `LateinitUsage` (production code; test source sets are excluded); the
  compiler rejects a cast that can never succeed (`allWarningsAsErrors`), so detekt `UnsafeCast` adds
  nothing; index access reviewer only. Severity: blocking.
- **C3** Swift: never a force unwrap `!`, `try!` or `as!` on external data. Why: each traps and
  kills the process. Example: none in production Swift. Enforced: SwiftLint `force_unwrapping`,
  `force_try`, `force_cast` (all errors) and `implicitly_unwrapped_optional`. Severity: blocking.
- **C4** An exception thrown by Kotlin that Swift calls follows the `@Throws` policy in
  `tm-kmp-shared` ("`@Throws` policy", `swift-interop.md`); do not restate it there or here. Why: an undeclared
  exception terminates the iOS process. Example: `SaveActivityUseCase`. Enforced: reviewer only.
  Severity: blocking.
- **C5** Android: work in `onReceive`, `onStartCommand` or another component callback stays inside
  its time limit (a receiver 10 s, `startForeground` within 5 s of `startForegroundService`);
  anything longer moves to a coroutine or worker. Why: the system kills or ANRs the app. Example:
  `TrackingService.onStartCommand` calls `startForeground` first. Enforced: reviewer only.
  Severity: blocking.
- **C6** Android: an attached `View` (a `MapView` and the callbacks of the Maps SDK included) is read
  or changed only on the main thread. Why: a change from another thread can leave a sync barrier in
  the main thread's message queue, which then stops handling messages with no crash and no log (an
  ANR; fixed only from Android 17). Example: no example yet. Enforced: reviewer only. Severity:
  blocking.

**Judging C1.** A finding of C1 proves two things in its text: the thread, as the chain of callers from
the entry point (a lifecycle callback, a composable body, a `viewModelScope` or `lifecycleScope`
launch, which run on `Main`) down to the call, quoted caller by caller; and that the call blocks.
These are not findings: reading `StateFlow.value` or a flow seeded with its value; a suspending call
(it suspends, it does not block the thread); `runBlocking` on a worker thread, which blocks that
worker only; a wait of a frame or two. Leave out what the chain does not prove.

## Exceptions

- **E1** Catch the narrowest type that the code can handle; a broad `Exception` only at a boundary
  that maps every failure (repository, ViewModel, `SafeApiCall`), never `Throwable`. Why: a broad
  catch hides bugs and can swallow `Error`s. Example: `SafeApiCall.kt`, `RouteViewModel`'s
  `catch (e: CancellationException) { throw e } catch (_: Exception)`. Enforced: detekt
  `TooGenericExceptionCaught` and `TooGenericExceptionThrown` (on by default, `@Suppress` needs
  human approval). `TooGenericExceptionCaught` skips a catch whose variable name matches detekt's
  default `allowedExceptionNameRegex`, `_|(ignore|expected).*` (detekt 1.23.8; `config/detekt/detekt.yml`
  keeps it), so a catch named `expected` or `ignore` is checked by neither this rule nor E2's
  `SwallowedException`, and the review reads it. Such a catch must still handle or surface its failure
  (E2). Severity: blocking.
- **E2** Never swallow an exception: handle it, rethrow it, or turn it into state or an event; the
  rules are `pr-review` item 13 and `tm-kmp-shared` ("Cancellation"). Why: a swallowed failure
  is invisible to the user and to the next developer. Example: `TrackingViewModel` Finish
  (`keepForRetry` plus `ShowError`). Enforced: detekt `SwallowedException` (on by default; it
  skips an exception whose name matches `_|(ignore|expected).*`, the same exemption as E1's
  `TooGenericExceptionCaught`, so no tool checks a catch named `expected` or `ignore`: the review reads it),
  SwiftLint `optional_try`. A catch with such a name must still handle or surface its failure.
  Severity: blocking.
- **E3** An error the user can act on reaches the UI state through the existing error model
  (`RouteError` to `RouteUiError`, `tm-kmp-shared` "Existing error model"), not a log line. Why: a
  logged error leaves the screen as if it worked. Example: `TrackingViewModel` (`ShowError`).
  Enforced: reviewer only. Severity: blocking.
- **E4** The failure of a background job (a coroutine, a `Task`, a service) is observable as state
  or an event, not lost. Why: a failed save or sync the user never hears about is data loss.
  Example: `ObserveActivitiesUseCase` emits `Failed`. Enforced: SwiftLint `unhandled_throwing_task` (on, for a `Task` whose error nothing reads); otherwise reviewer only. Severity: blocking.
  Accepted exception (owner, PR #250): the route draft. `RouteDraftSaver` logs a failed save or read,
  planning goes on, no notice; the plan is cheap to make again, not data the user recorded.
- **E5** Nothing the crash reporting vendor receives carries location or route data: no coordinates,
  path, polyline, waypoint, address or place name in an exception's message (or a cause's message), a
  custom key or a crash log, on either platform. A library exception whose message can hold them (a Ktor
  request URL, a serialization error's JSON input) stays wrapped where it is caught (`RouteError`, which
  has no message and keeps it as a property, not as its `cause`), never rethrown as it is. Why: Crashlytics
  sends the class, message and causes of every uncaught exception, and every key and log, to Firebase, and
  the owner's decision of 2026-11-25 keeps location and route data out of it. Example:
  `failOnNonSuccessStatus` (names the HTTP status, not the request URL). Enforced: reviewer only.
  Severity: blocking.
- **E6** No log line carries location or route data: a `Logger` call or a direct `Log.*` call never interpolates
  coordinates, a path, a waypoint, a location update or a stored draft or session, and it names an exception by its
  class (`${expected::class.simpleName}`), never by its message, which can hold a stored row's JSON. A release build
  drops debug lines (`AndroidLogger` writes `debug` only when the app is debuggable) and keeps error lines, so the rule
  holds at every level. Why: the owner's decision of 2026-12-07 keeps location history on the device, and a log is
  read by other tools (adb, a bug report). Example: `RouteDraftSaver` (logs the exception's class). Enforced: reviewer
  only; `git grep -nE '\.(debug|error)\(.*\$' -- '*.kt'` lists every interpolating log line (a `Logger` through any
  name), and `git grep -nE 'Log\.[a-z]\(.*\$' -- '*.kt'` the direct ones, each to be read. Severity: blocking.

## Dispatchers and threads

- **D1** No hard-coded `Dispatchers.*` in a class, not as a default argument either: inject a
  `CoroutineDispatcher` (or a scope); only a DI module and the application root name `Dispatchers`.
  Why: a test cannot replace it. Example: the DI module `CommonTrackingModule` names
  `Dispatchers.Default` (scope). Enforced: detekt `InjectDispatcher` (typed run; it
  skips `di/*Module.kt` and the test source sets). Severity: blocking.
- **D2** `Main` for UI state only, `IO` for blocking IO, `Default` for CPU work. Why: a wrong pool
  starves the UI or the IO threads. Example: `ActivityHistoryRepositoryImpl` (IO). Enforced:
  reviewer only. Severity: blocking when it puts blocking work on `Main` (C1), else important.
- **D3** The `withContext` switch lives once, in the layer that does the blocking work (the
  repository or data source), never in a ViewModel or use case. Why: the caller then needs no
  knowledge of what blocks. Example: `ActivityHistoryRepositoryImpl`, `UserProfileRepositoryImpl`.
  Enforced: reviewer only. Severity: important.
- **D4** No `Dispatchers.Unconfined` and no `GlobalScope` in production code. Why: no lifecycle,
  no cancellation, untestable ordering. Example: none in production code. Enforced: detekt
  `ForbiddenImport` (`GlobalScope` import) and `GlobalCoroutineUsage` (typed run); `Unconfined`
  reviewer only. Severity: blocking.
- **D5** Tests inject a test dispatcher (`tm-testing`, `tm-android` "Tests"). Why: real
  dispatchers make tests slow and flaky. Example: `tm-testing`. Enforced: reviewer only.
  Severity: important.
- **D6** iOS: UI-facing types are `@MainActor`; no blocking work in `body` or on the main actor.
  Why: the same as C1. Example: `HistoryViewModel` (`@MainActor`). Enforced: reviewer only.
  Severity: blocking when it blocks the main actor, else important.
- **D7** iOS: a `Task { }` made in a `@MainActor` context inherits the main actor, so blocking work in
  any statement of its body (early-return, cancellation and cleanup branches included) goes to
  `Task.detached` or an explicit non-main executor. Why: the same as C1 and D6. Whether a
  `nonisolated async` function hops off its caller depends on the module that defines it (the app
  target has `SWIFT_APPROACHABLE_CONCURRENCY`, the six `Package.swift` files do not): do not reason
  from a doc comment. To run blocking work off the main actor without `Task.detached`, mark the
  function `@concurrent` (it always runs on the global executor): one compile check in a package
  with the shape of ours (tools-version 5.9, language mode 5, `.iOS("26.5")`) accepted it. Example: #219 called `discardSnapshotFile` (`FileManager.removeItem`) in the
  cancel branch of `TrackingMapView`'s snapshot `Task`, on the main actor, until `Task.detached`.
  Enforced: reviewer only. Severity: blocking when it blocks the main actor, else important.

- **D8** A class that reads or writes storage (a database access object, a key-value store, a file) switches
  to its injected I/O dispatcher itself, in every method that touches the storage; the dispatcher is a
  constructor parameter. Why: a caller then never depends on the context the storage library happens to run
  its queries on, which a configuration or a library version can change. Example:
  `ActivityHistoryRepositoryImpl`, `TrackingSessionStoreImpl`, `RouteDraftStoreImpl` (a test per class that
  fails when its `withContext` is removed). Enforced: reviewer only; no tool knows which classes touch
  storage (a candidate: a script that fails when a file with a `Dao` or key-value-store constructor parameter has no
  `withContext(`; not built, the owner decides). Severity: important.
- **D9** Code that runs in a scope the framework owns (the scope of a service, a screen or a ViewModel) runs on
  the main thread: anything blocking or heavy in it goes through an injected dispatcher, and a heavy singleton
  (one whose construction reads the disk or opens a database) is not first built there; its owner takes it
  through a holder that builds it off the main thread and returns at once when it exists. Why: the first
  caller in a new process pays the whole construction, and a cold restart is a new process. Example:
  `TrackingService` takes `TrackingSessionManager` through `OffMainLazy`; `TrailMetricsApplication` builds the first screens' singletons with `warmUp`. Enforced: the debug StrictMode
  policy logs a disk read on the main thread until the first map is shown (M8); after that, and otherwise, reviewer only. Severity: blocking when the
  reviewer verifies a blocking call in the chain (C1), else important.


R4, R6, M4, P7 are merged into M2, M1, R3, M5.

## Mechanical rules

Rules that a tool can check go to the tool, not to more prose here. Do not add a prose rule for
something a tool rule would check. The gate and CI run `./gradlew detekt detektTyped`: the plain task
reads every source set, the typed one resolves types in the Android and common source sets of every
module (`iosMain` and `iosTest` get the plain task only: detekt 1.23.8 has no type resolution for
them). These robustness rules fire (each shown on a planted case): `InjectDispatcher`,
`SleepInsteadOfDelay`, `GlobalCoroutineUsage`, `CastToNullableType`, `LateinitUsage`,
`ElseCaseInsteadOfExhaustiveWhen`, `ThrowingExceptionInMain` and `NotImplementedDeclaration`.
detekt 1.23.8 embeds Kotlin 2.0.21 and cannot read the metadata of Kotlin 2.4 libraries, so a call of a
Kotlin-declared library function stays unresolved. Off for that reason, with the reason in
`config/detekt/detekt.yml`: `RedundantSuspendModifier` (false hits on `delay` and `collect`) and
`SuspendFunSwallowedCancellation`; `ForbiddenMethodCall` does not fire for `println` and `print` (`scripts/check-no-println.sh` does).

## Known deviations in the current code

Don't copy these as a pattern for new code. Each names its board record.
- `TrackingSessionManager` keeps a scope (`scope`) and launches `_state.collect { persist(it) }` from
  `init`; `RouteDraftSaver` has the same shape. Both are documented in the code and stay as they are
  (M9).
- A failed post of the session-ended notification is not shown to the user, on either platform (owner decision of
  2026-12-03): no line on the Finish card or anywhere else. The notifier records it (`lastPostOutcome`: `Failed` or
  `NotificationsDisabled` on Android, `.failed` or `.notAuthorized` on iOS) and logs a failed post at error level
  (`Logger.error` on Android, `notifierLogger.error` on iOS); notifications switched off are the user's choice and are
  logged at debug level only (E3, E4).
- detekt does not check `runCatching`
  around a suspend call, or a redundant `suspend`; see "Mechanical rules".
