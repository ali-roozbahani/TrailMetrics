# KMP Migration — Learnings

Real gotchas and decisions hit while converting TrailMetrics to Kotlin Multiplatform.
Written for interview prep — each entry should answer "why did you do it this way?"

---

## AGP 9.0+ requires a dedicated plugin for KMP Android targets

`com.android.library` + `org.jetbrains.kotlin.multiplatform` together is no longer
supported since AGP 9.0. Must use `com.android.kotlin.multiplatform.library` instead,
with Android target config moved into `kotlin { android { ... } }` (replaces the
separate `androidTarget()` + top-level `android {}` block).

Also: the JVM-only test source set is now called `androidHostTest`, not `androidUnitTest`
(the old name from the `com.android.library` + KMP combo).

---

## `commonMain` being free of `android.*` imports doesn't mean it's platform-agnostic

Kotlin code with zero Android imports can still be secretly JVM-only, because Kotlin
stdlib itself isn't 100% shared:

- `Math.toRadians()` etc. — that's `java.lang.Math`, JVM-only. Cross-platform
  replacement: `kotlin.math.*` (has `PI`, `sin`, `cos`, `atan2`, `sqrt`, `pow`, but
  no `toRadians` — trivial to write manually: `degrees * PI / 180`).
- `"%.2f".format(value)` (`String.format`) — relies on `java.util.Formatter`, JVM-only.
  **No cross-platform equivalent exists in kotlin-stdlib-common** — this is a real,
  known gap (deliberate: locale-aware number formatting isn't something stdlib-common
  standardizes). Three common fixes:
    1. Write a manual fixed-point formatter in pure Kotlin (round before splitting
       int/fraction parts to avoid truncation bugs)
    2. `expect`/`actual` per platform, delegating to each platform's native formatter
    3. A third-party KMP library (no de facto standard exists, unlike e.g.
       `kotlinx-datetime` for dates)
       This project used (1) at first (`MetricsFormatter.formatFixed` in `domain`): 1-2
       decimals and no locale requirement made a manual formatter the smallest fix. It was
       removed (epic `locale-formatted-metrics`) once the units and separators had to follow
       the user's locale: a manual formatter writes one decimal separator and one set of unit
       words, and the unit words and placeholders belong in each platform's resources. Now
       `domain` hands over SI values and each platform formats them with its own locale-aware
       formatter (Android: ICU `NumberFormat` in `core-ui`'s `MetricTexts`; iOS: Foundation
       format styles in DesignSystem's `MetricsFormat`), which is neither (1) nor (2): no
       shared formatting code at all.
- Lesson: the only way to be sure code is really shareable is to actually compile it
  for a second target (`./gradlew :domain:compileKotlinIosSimulatorArm64`) — reading
  the source isn't enough.

---

## Test migration deferred: `androidHostTest` (JVM-only) vs `commonTest`

`domain`'s existing tests (mockk + Truth + JUnit) were moved to `androidHostTest`
rather than `commonTest`, because none of those three test libraries publish
Kotlin/Native artifacts. Moving code to `commonMain` only proves it *compiles* for
iOS — it says nothing about whether it's *correct* there, since no test currently
runs on the iOS target.

Tracked as follow-up: migrate to `commonTest` using `kotlin.test` assertions and 
hand-written fakes (for `LocationRepository`, `Clock`, `Logger`,
`TrackingServiceLauncher`) in place of `mockk`.

---

## Migration surfaced a pre-existing test gap: order-insensitive assertions on ordered data

While converting Truth's `containsExactly(...)` (order-independent by default,
unless `.inOrder()` is chained) to kotlin.test, found that all 9 usages across
RouteProgressTest and UpdateTrackingStateUseCaseTest lacked `.inOrder()` — meaning
they never verified point order, despite asserting on GPS path data where order is
semantically meaningful (a traveled path isn't the same if points are reordered).

Preserved the original (order-insensitive) behavior during this migration to keep
it a pure library swap. Tracked as follow-up: tighten these assertions to check
order too, since it's a real correctness gap independent of KMP.

---

## Kotlin/Native restricts characters in backtick test names

JVM tests with backtick-quoted display names (e.g. `` `does X, updates Y` ``) allow
almost any character, since the name is just a JVM method name. Kotlin/Native
rejects some characters (comma confirmed: "Name contains illegal characters: ',''")
at compile time — the name has to work as an exported symbol usable from
Objective-C/Swift, which doesn't allow commas in identifiers.

Practical rule: avoid commas (and likely other punctuation) in backtick test names
for any file under commonTest, since it must compile for both JVM and Native
targets. Use "and" or spaces instead.

---

## iOS Simulator tests require a runtime download, separate from Xcode itself

Installing Xcode does not include any iOS Simulator runtime by default (confirmed:
`xcrun simctl list runtimes` returned empty on a fresh Xcode install). Kotlin/Native
test tasks like `iosSimulatorArm64Test` need an actual runtime to boot a simulator
against.

Fix: `xcodebuild -downloadPlatform iOS` (or Xcode > Settings > Platforms > iOS).
Direct analogy to Android: this is the iOS equivalent of downloading a system image
via the Android SDK Manager before an AVD can boot.

---

## Manual fakes over mocking frameworks for KMP

mockk (like Truth/JUnit) has no Kotlin/Native artifacts, so mocked dependencies
in tests had to become hand-written fakes to run in commonTest. Two design
decisions worth remembering:

1. **Fakes need mutable behavior, not just mutable state.** A first pass at
   `FakeClock` took its return sequence via constructor (`FakeClock(vararg values)`),
   mirroring how mockk's `every {}` is called per-test. But the object under test
   is often constructed once in `@BeforeTest`, before each test's specific
   values are known. Fix: expose a `setValues(...)` method that can be called
   from within each test, after construction — matching the timing of mockk's
   per-test `every {}` calls rather than the timing of object creation. (It is
   now two such setters, `setWallClockValues(...)` and
   `setElapsedRealtimeValues(...)`, one per `Clock` method.)

2. **Not every dependency needs a fake.** `CalorieCalculator` is a concrete,
   pure, deterministic class (no I/O) — it was left as a real instance in
   `SaveActivityUseCaseTest` rather than mocked/faked. Rule of thumb: fake or
   mock only at I/O boundaries (network, disk, sensors, system clock); pure
   logic should just be used directly, since fixture behavior for it doesn't
   need faking and its correctness is covered by CalorieCalculatorTest already.
   Bonus: computing the test's expected value by calling the real calculator
   (instead of hardcoding a number) keeps the test resilient to intentional
   formula changes and catches accidental ones.

---

## Phase A (domain module) complete

`domain` is now a fully verified KMP module: all production code compiles for
Android + iOS, and all 7 test files run (not just compile) on both
`testAndroidHostTest` and `iosSimulatorArm64Test`, using kotlin.test + hand-written
fakes instead of JUnit/Truth/mockk. Zero JVM-only test dependencies remain.

Next: Phase B (data module) — Ktor engine swap, Room KMP driver, and designing
expect/actual boundaries for SharedPreferences, Play Services Location, and the
Android foreground Service (per the original ClaudeCode investigation report).

---

## AGP's built-in Kotlin doesn't support BuildConfig for KMP Android modules

`com.android.kotlin.multiplatform.library` has no BuildConfig feature at all —
Google's own docs confirm this is intentional: the plugin is "variant-agnostic"
(no build types/flavors), and BuildConfig is inherently a variant-scoped concept.
Official recommendation: use a third-party plugin like BuildKonfig, or a custom
Gradle task.

Chose BuildKonfig (`com.codingfeline.buildkonfig`) since it natively supports the
exact split needed here: `defaultConfigs` for values shared across platforms
(`DIRECTIONS_API_KEY`), and `targetConfigs { create("android") { ... } }` for
values that only make sense on one platform (`ANDROID_CERT_SHA1`, which later moved to the app's build types, because
each build type is signed by its own certificate). Under the
hood it generates a real `expect`/`actual` `BuildKonfig` class per source set —
exactly the pattern we'd have hand-written with `expect`/`actual`, just automated.

---

## AGP 9's "built-in Kotlin" sets a Kotlin Gradle Plugin floor (2.2.10), not a ceiling

AGP 9.0+ has a runtime dependency on KGP 2.2.10 and will auto-upgrade a lower
project Kotlin version to match — this is a *minimum*, not a strict pin. This
was easy to misdiagnose as "AGP won't allow a Kotlin version other than 2.2.10."

The actual conflict encountered was different: a Kotlin Gradle plugin dependency
(BuildKonfig, at any version tried) required a newer transitive `kotlin-gradle-plugin`
than the version Gradle's own embedded Kotlin (used for kotlin-dsl script
evaluation) allows, causing an `org.jetbrains:annotations` version conflict
("Pinned to the embedded Kotlin"). Downgrading BuildKonfig repeatedly only shifted
which KGP version it wanted — it never fixed the underlying mismatch. The actual
fix: bump the project's own Kotlin version high enough (2.4.10) that every
plugin's requirement lines up consistently across the whole buildscript classpath.

Lesson: a version conflict naming a specific transitive artifact (not the plugin
you're adding) is a signal to check the *whole* dependency graph's alignment,
not just retry different versions of the one plugin you just added.

---

## KSP decoupled its versioning from Kotlin's around Kotlin 2.3

Older KSP releases used a joined `<kotlin-version>-<ksp-version>` scheme (e.g.
`2.2.10-2.0.2`), requiring an exact-matching KSP release for every Kotlin version.
Starting around Kotlin 2.3, KSP switched to independent version numbers (e.g.
`2.3.11`) that support a *range* of Kotlin versions internally (KSP2 is built on
the Kotlin Analysis API, which is less tightly coupled to a specific compiler
build). Check the real published version list
(`com.google.devtools.ksp.gradle.plugin` on Maven) rather than guessing a
`<kotlin>-<ksp>` string for recent Kotlin versions — it may no longer exist in
that format.

---

## `platform(...)` needs a `project.dependencies.` prefix inside KMP source set blocks

`commonMain.dependencies { }` (and other KMP source set dependency blocks) use
`KotlinDependencyHandler`, not Gradle's normal `DependencyHandler` — so the usual
`platform(libs.someBom)` helper isn't in scope. Fix: `project.dependencies.platform(libs.someBom)`,
which reaches back to the project's real `DependencyHandler` where `platform()`
is defined.

---

## Task names differ between `domain` and `data` under the same KMP Android plugin

`domain`'s Android-target compile task is `compileKotlinIosSimulatorArm64` /
implied `compileKotlinAndroid`-style naming, but `data`'s equivalent turned out
to be `compileAndroidMain` — a different naming convention for what's
conceptually the same operation, likely because `data` has additional KSP-driven
source generation folded into that task's name. Lesson (repeated from Phase A):
never guess a task name for this plugin — always confirm with
`./gradlew :<module>:tasks --all`.

---

## kotlin.time.Clock replaced the need for kotlinx-datetime for simple "current time" needs

Since Kotlin 2.1.20, `kotlin.time.Clock` and `kotlin.time.Instant` are part of the
standard library itself — no external dependency needed for basic "get current
time as epoch millis" use cases (`Clock.System.now().toEpochMilliseconds()`).

Initially added `kotlinx-datetime` as a dependency for this (following older,
common advice), then discovered it wasn't needed: on a recent Kotlin version
(2.4.10 here), IDE flagged `kotlinx.datetime.Clock` itself as deprecated in favor
of `kotlin.time.Clock`. Removed the kotlinx-datetime dependency entirely.

Lesson: verify against current stdlib before reaching for a well-known
multiplatform library — some historically "you need a library for this" gaps
get closed by the language itself over time.

---

## `Dispatchers.IO` needs an explicit import for multiplatform code

`Dispatchers.IO` exists as a JVM-only direct member (internal on Native), but
kotlinx.coroutines also provides a genuinely multiplatform version as a
top-level extension property in the same package. Without an explicit
`import kotlinx.coroutines.IO`, common code resolves to the JVM member (which
fails to compile for Native targets with "internal in 'Dispatchers'").
Adding the explicit import switches resolution to the multiplatform extension
property, which has a real implementation for Native too — no need to fall
back to `Dispatchers.Default`.

---

## Kotlin/Native forbids mixing Objective-C and Kotlin supertypes in one class

A class can't simultaneously extend `NSObject` / implement an Objective-C
protocol (like `CLLocationManagerDelegateProtocol`) AND implement a pure Kotlin
interface (like domain's `LocationRepository`). Compiler error: "Mixing Kotlin
and Objective-C supertypes is not supported."

This is a fundamental object-model mismatch (Kotlin vtables vs Objective-C
message-passing), not a missing flag or workaround. Fix: split into two
classes using composition instead of one class using multiple inheritance --
a small private `NSObject`-based delegate class that only implements the
Objective-C protocol, held as a property inside the main class that
implements the pure-Kotlin interface. Callbacks flow from the private
delegate to the outer class via constructor-injected lambdas.

This pattern (private ObjC-interop delegate + composition) is the standard
approach any time a class needs to both consume a delegate-based Apple API
and satisfy a shared Kotlin interface -- not a one-off workaround for
CLLocationManager specifically.

---

## Phase B major milestone: hardest cross-platform boundary (Location) done

`LocationRepositoryImpl` (Android, FusedLocationProviderClient/Play Services,
callback-based) now has a full iOS counterpart (`IosLocationRepositoryImpl`,
CLLocationManager/CoreLocation, delegate-based) implementing the same
`LocationRepository` domain interface. Both compile and both modules
(:data:compileAndroidMain, :data:compileKotlinIosSimulatorArm64) pass.

Remaining data module work: TrackingService (Android foreground service --
no iOS equivalent exists, will need a different mechanism entirely for
background tracking on iOS), UserProfileRepositoryImpl (SharedPreferences ->
NSUserDefaults), and their DI modules.

---

## iOS has no equivalent to Android's persistent ongoing notification

Android's foreground Service + `NotificationCompat.setOngoing(true)` pattern
(a silent, continuously-updating notification) has no direct iOS counterpart.
`UNUserNotificationCenter` is designed for one-shot alerts; repeatedly
re-posting one to show live status would spam the user with interruptions.

The real iOS analog is **Live Activities** (ActivityKit, Lock Screen +
Dynamic Island), but it's a Swift-only, async/await-based framework not
practical to drive from Kotlin/Native. Decision: implement only the
background-location mechanism in the KMP data module
(`CLLocationManager.allowsBackgroundLocationUpdates`), and defer any
Live Activity UI to the native SwiftUI app layer (Phase D) -- notification
presentation is inherently a platform-UI concern here, not shared logic.

---

## Room's BundledSQLiteDriver has no host-JVM native lib (UnsatisfiedLinkError)

Room's BundledSQLiteDriver loads a real native SQLite library at runtime.
In `data`'s host tests it resolves to the Android artifact, which only
ships SQLite binaries compiled for Android, so the host JVM fails with
`UnsatisfiedLinkError: no sqliteJni in java.library.path`. Robolectric is
not the cause: a Room test with no Robolectric runner and a Context-free
`Room.inMemoryDatabaseBuilder<T>()` fails the same way, even run alone
(verified in #34). Google's own docs explicitly say: "We don't recommend
Android local unit tests with Robolectric. Use local JVM tests using Room
KMP instead."

Current handling: the Room/database suite lives in `commonTest` as an
abstract class, and each platform's test source set supplies the database
(see "BundledSQLiteDriver's Android artifact has no host-JVM native lib
(androidHostTest)" below).

Tests that need a genuine Android API (e.g. UserProfileRepositoryImplTest's
SharedPreferences) still legitimately need Robolectric -- that's unrelated
to the SQLite native-lib problem.

---

## Room 3.0.2 doesn't publish iosX64 artifacts yet

Room 3.0's early stable releases (3.0.2 as of this writing) only ship KMP
artifacts for `iosArm64` and `iosSimulatorArm64` -- not `iosX64` (Intel
simulator). Since this target was already non-runnable on an Apple Silicon
Mac ("architecture mismatch" warnings throughout the domain/data KMP
migration) and Apple is phasing out Intel Mac support generally, removed
`iosX64()` from `data`'s target list rather than working around a
dependency gap for a platform with shrinking relevance. `domain` (no Room
dependency) declared iosX64() without issue -- this is scoped to modules
that actually depend on Room. `domain` and `core` dropped it too on
2026-11-17: no module consumed those slices (`shared` and `data` have no x64
target), and the gate's `allTests` compiled and linked them on every run.

---

## Room 3.0 renamed more than just the package

Beyond the androidx.room -> androidx.room3 namespace change, some annotations
were renamed outright, not just relocated: TypeConverter/TypeConverters
became ColumnTypeConverter/ColumnTypeConverters (identical semantics/usage,
new name). This wasn't documented clearly in the migration guide encountered
during this project's research -- discovered by decompiling the actual
3.0.2 artifact JAR when KSP reported a MissingType error. Lesson: for a
very recently released major version, verifying against the actual
compiled artifact can be more reliable than the migration docs, which may
lag behind the final API.

---

## BundledSQLiteDriver's Android artifact has no host-JVM native lib (androidHostTest)

Room's BundledSQLiteDriver publishes a separate native binary per target,
including one specifically compiled for the Android runtime (ART/Bionic).
`androidHostTest` (Robolectric) only *simulates* Android APIs -- the actual
process is a plain JVM running on the host OS (macOS here), so the
Android-targeted native binary is ABI-incompatible with it
(UnsatisfiedLinkError: no sqliteJni in java.library.path). This is distinct
from iOS, where Kotlin/Native compiles tests directly to a real binary for
the actual iOS Simulator runtime -- no simulation layer involved.

The host test doesn't need the bundled driver, and no androidDeviceTest is
needed either. `room3-runtime-android` already depends on
`androidx.sqlite:sqlite-framework`, which contains `AndroidSQLiteDriver`, so
it is on the host-test classpath with no new dependency. Under Robolectric
that driver runs on the platform SQLite Robolectric ships for the host.

Current setup: `ActivityHistoryRepositoryImplTest` in `commonTest` is
abstract with `abstract fun createDatabase()`. Two thin subclasses supply
the database:
- `androidHostTest`: `@RunWith(RobolectricTestRunner::class)`,
  `Room.inMemoryDatabaseBuilder<TrailMetricsDatabase>(context)
  .setDriver(AndroidSQLiteDriver()).build()`. `getApplicationContext<Context>()`
  needs its type argument spelled out there.
- `iosTest`: the app's own `getRoomDatabase(Room.inMemoryDatabaseBuilder())`,
  i.e. the bundled driver.

So the suite runs on `testAndroidHostTest` (visible to Kover and CI's ubuntu
job) and on `iosSimulatorArm64Test`. Production code still sets
`BundledSQLiteDriver` in `getRoomDatabase()` for both platforms; only the
host test swaps the driver. What that leaves uncovered: the Android host run
exercises the platform SQLite, not the bundled one the app ships, so the
bundled driver is covered only by the iOS run, and the `setDriver(...)` line
in `getRoomDatabase()` stays uncovered on Android.

---

## Phase B (data module) core migration complete

`data` now compiles on Android and iOS, with all repositories, DI modules,
and the Room database working on both platforms. Remaining before Phase B
is fully closed: migrate the two Robolectric-based tests
(ActivityHistoryRepositoryImplTest, UserProfileRepositoryImplTest) from
src/test to androidHostTest (they stay JVM-only, same reasoning as
domain's mockk-based tests -- Robolectric has no Kotlin/Native artifacts).

Full cross-module verification passed: :app:compileDebugKotlin succeeds,
confirming feature-route/feature-tracking/feature-history modules are
still compatible with the new data module surface.

---

## Phase C — Shared Module & XCFramework Export

- Umbrella module pattern: a dedicated `shared` KMP module (not `data`) owns
  DI composition and XCFramework export. `data`/`domain` stay focused on
  their own concerns; `shared` only aggregates + exposes `initKoin()`.
- `export()` in a Kotlin/Native framework block requires the exported
  module to be an `api(...)` dependency, not `implementation(...)` —
  otherwise its symbols aren't visible to Swift even with `export()`.
- Koin idiom for cross-platform composition root: `expect val platformModules`
    + a shared `fun initKoin(appDeclaration: KoinAppDeclaration = {})` in
      commonMain. Android calls `initKoin { androidContext(this) }`; iOS calls
      a `doInitKoinIos()` wrapper with no args. Feature-only (Compose UI) Koin
      modules stay out of `shared` and get passed via `appDeclaration` from
      the platform's real composition root (Android's `Application`).
- Inline `reified` functions like Koin's `get<T>()` do NOT export to
  Objective-C/Swift. Need a `KoinHelper : KoinComponent` bridge class in
  `iosMain` with concrete, non-generic getter functions per dependency.
- Kotlin `Flow<T>` exports to Swift as a near-unusable generic Objective-C
  type by default (no `for await`, generic type erased). SKIE
  (`co.touchlab.skie`, applied only in the framework-exporting module —
  here `shared`, not `domain`/`data`) rewrites Flow → Swift AsyncSequence
  and suspend fun → async/await in the generated header, with zero
  Kotlin-side code changes required.
- XCFramework must be rebuilt (`:shared:assembleTrailMetricsSharedDebugXCFramework`)
  after ANY change to `domain`, `data`, or `shared` source — Xcode does not
  know to do this automatically. Manual builds are risky to forget (solved
  in Phase D via an automated Run Script phase, see below).

---

## Phase D — iOS SPM Modularization + Xcode/Gradle Integration

- iOS equivalent of Gradle feature modules is local Swift Packages (SPM),
  one per feature, living under `iosApp/Packages/`.
- A binary XCFramework can't be depended on directly by multiple sibling
  SPM packages without repeating the relative path everywhere. Standard
  fix: wrap it once in a thin `SharedKit` package
  (`.binaryTarget` + `@_exported import TrailMetricsShared`), and have
  every feature package depend on `SharedKit` instead of the framework
  directly. The app target also drops its direct XCFramework link in
  favor of depending only on `SharedKit`.
- When creating a new local SPM package, choose "Don't add to any project
  or workspace" in the save dialog, then manually wire it via
  File → Add Package Dependencies → Add Local... This avoids Xcode
  silently doing unexpected project wiring.
- Xcode Run Script build phases run every build unless given at least one
  Output File. That is NOT cosmetic: with Output Files and no Input Files,
  Xcode skips the phase entirely once the outputs exist, so a script's own
  "skip if unchanged" logic never runs. See "Xcode skipped the KMP build
  phase" at the end of this file.
- Xcode's User Script Sandboxing (`ENABLE_USER_SCRIPT_SANDBOXING`) blocks
  Gradle/Kotlin-Native subprocess and file operations invoked from a Run
  Script phase. Must be set to NO in Build Settings for any KMP project
  that triggers Gradle from an Xcode build phase.
- Practical incremental-build script pattern: hash the content of the
  KMP inputs (sources and Gradle build files), compare to a stamp file,
  only invoke Gradle when the hash changed. Plain Xcode Input/Output File
  tracking is unreliable here because it only watches direct folder
  mtimes, not deep recursive content changes.

### Reference: Incremental KMP rebuild (scheme pre-action + Run Script phase)

The logic lives in one script, `scripts/build-kmp-framework.sh`, with three
callers:

- The shared `TrailMetrics` scheme's Build pre-action
  (`iosApp/TrailMetrics.xcodeproj/xcshareddata/xcschemes/TrailMetrics.xcscheme`)
  runs it before Xcode starts the build, so the framework is current when
  Xcode copies it and compiles the Swift packages.
- The TrailMetrics target's "Build KMP Shared Framework" Run Script phase
  (first phase, "Based on dependency analysis" off, i.e.
  `alwaysOutOfDate = 1`; Output Files `$(SRCROOT)/../shared/build/.xcode_kmp_stamp`)
  runs it with `--build-phase` as a safety net. If the pre-action didn't
  run, it rebuilds and fails the build with "build again".
- `scripts/pre-push-check.sh` runs it before the iOS build and package
  tests.

The script hashes the content of every `*.kt`/`*.kts` under `domain/src
data/src core/src shared/src`, plus `settings.gradle.kts`,
`build.gradle.kts`, `gradle.properties`, `gradle/libs.versions.toml`,
`gradle/wrapper/gradle-wrapper.properties`, the four modules'
`build.gradle.kts` and `local.properties` (if present), compares against
`shared/build/.xcode_kmp_stamp`, and runs
`./gradlew :shared:assembleTrailMetricsSharedDebugXCFramework` when the
hash differs or the XCFramework is missing. It deletes the stamp before
Gradle runs and writes it only after Gradle succeeds.

Also required in Build Settings: `ENABLE_USER_SCRIPT_SANDBOXING = NO`,
otherwise the Gradle invocation fails with
`Execution failed for task ':shared:checkSandboxAndWriteProtection'`.

Decision (2026-10-05): `gradlew`, `gradle/wrapper/gradle-wrapper.jar` and
`gradle/gradle-daemon-jvm.properties` are not framework inputs and stay out
of the hash, because they only launch the Gradle version that the hashed
`gradle-wrapper.properties` names or select the daemon's JVM; the gate's
iOS filter lists them on purpose so its iOS steps still run for them, and
a diff of only these files leaves a matching stamp "up to date" (delete
the stamp if one of them ever does change the framework).

---

## Phase I — Enforcement (allWarningsAsErrors, Detekt, SwiftLint) and CI

- `allWarningsAsErrors = true`, applied project-wide via `subprojects { }`
  in the root `build.gradle.kts`, needs separate `plugins.withId(...)`
  blocks configuring the matching `Kotlin*ProjectExtension` — a mixed
  Android+KMP module graph has several plugin types present across
  different modules, and there's no single extension type that covers all
  of them. The blocks are `org.jetbrains.kotlin.jvm`,
  `org.jetbrains.kotlin.multiplatform` (the KMP modules), and
  `com.android.application` / `com.android.library` / `com.android.test`
  (the `androidApp/*` modules; `com.android.test` is `androidApp/benchmark`).
- AGP 9 built-in Kotlin: `androidApp/*` modules never apply
  `org.jetbrains.kotlin.android`. AGP applies `KotlinBaseApiPlugin` and
  registers the `kotlin` extension (still typed
  `KotlinAndroidProjectExtension`) itself. The original Phase I setup
  guarded on `org.jetbrains.kotlin.android`, which never fired, so all
  five `androidApp/*` modules silently compiled with
  `allWarningsAsErrors = false` until
  `bugfix/android-warnings-as-errors` switched the guard to the AGP plugin
  ids. `com.android.kotlin.multiplatform.library` (the KMP modules) is a
  different id, so the AGP guard doesn't double-configure them. To check
  which extension a module really has, print
  `extensions.extensionsSchema.elements` from an init script (an init
  script can't reference KGP types, so it can't read the flag directly).
  The reliable proof is a temporary `@Deprecated` call that must fail
  with `warnings found and -Werror specified`.
- Turning this on immediately surfaces every pre-existing warning as a
  build failure. In this project that meant: unnecessary `as` casts in
  `domain`'s test suite (Kotlin's smart-cast already narrowed the type;
  the explicit cast was a leftover from before `assertIs<T>()` was
  introduced), and the `expect`/`actual class` Beta warning in `data`
  (silenced with the compiler flag below).
- Turning it on for `androidApp/*` surfaced exactly one warning: maps-compose's
  `MapEffect` in `TrackingScreen.kt` is `@MapsComposeExperimentalApi`
  (a warning-level `@RequiresOptIn`). It's the only way to get the raw
  `GoogleMap` for `snapshot { }`, so it's opted in at the call expression
  with `@OptIn(MapsComposeExperimentalApi::class)`, not suppressed.
- The `-Xexpect-actual-classes` flag itself needs to be added via
  `compileTaskProvider.configure { compilerOptions { ... } }`, not the
  older `compilerOptions.configure { }` on the `KotlinCompilation`
  directly — the latter is deprecated in current Kotlin Gradle plugin
  versions. Ironically, the first fix for a warning caused by turning on
  `allWarningsAsErrors` was itself a deprecated API needing replacement.
- `ActivityHistoryRepositoryImplTest` (in `data`'s `commonTest`) fails with
  `UnsatisfiedLinkError: no sqliteJni in java.library.path` (then
  `NoClassDefFoundError` at `BundledSQLiteDriver.jvmAndAndroid.kt`) when
  run under `testAndroidHostTest` with the bundled driver. Cause: the
  Android build of Room's `BundledSQLiteDriver`
  (`androidx.sqlite:sqlite-bundled`) only ships SQLite binaries compiled
  for Android, and `testAndroidHostTest` runs on a plain host JVM, which has
  no native SQLite library it can load. Not Robolectric or other tests in
  the same JVM: it fails identically when run alone (verified in #34). It
  used to be excluded from `testAndroidHostTest` with an
  `excludeTestsMatching` filter in `data/build.gradle.kts`. That filter is
  gone: the suite is now abstract and its host subclass uses
  `AndroidSQLiteDriver` under Robolectric, so it runs on both
  `testAndroidHostTest` and `iosSimulatorArm64Test`. See "BundledSQLiteDriver's
  Android artifact has no host-JVM native lib (androidHostTest)" above.
- `tasks.named("taskName")` is eager and will throw
  `UnknownTaskException` if the named task hasn't been created yet at the
  point the build script evaluates that line (task creation order in a
  KMP module isn't something to rely on). `tasks.withType<Test>().configureEach { }`
  with an `if (name == ...)` check inside is the lazy, order-independent
  equivalent — prefer it whenever conditionally configuring a task that a
  plugin creates.
- KSP + Android Lint have a known task-ordering gap: `lintAnalyzeAndroidHostTest`
  and `generateAndroidHostTestLintModel` read KSP's generated sources
  without Gradle being told about the dependency, causing "implicit
  dependency" validation failures on a full `./gradlew build`. Fixed with
  an `afterEvaluate` block adding `mustRunAfter("kspAndroidHostTest")` to
  the matching lint tasks. This is unrelated to any change made in this
  project — it surfaces the first time a full `build` (not just `assemble`
  or `test`) is run against a KMP module using both KSP and Android Lint.
- SwiftLint is not reliably preinstalled on GitHub Actions' `macos-latest`
  runners, so CI's `ios-build` job installs the release pinned in
  `config/swiftlint.pin` (it used to run an unpinned `brew install swiftlint`). A newer
  SwiftLint can reject an `excluded_match_kinds` name of the `optional_try`
  rule and switch it off without failing `--strict`; that is why
  `scripts/check-optional-try.sh --self-test` runs next to it.
- iOS CI (`xcodebuild build -destination "generic/platform=iOS Simulator"`)
  needs the XCFramework built *before* `xcodebuild` runs, via an explicit
  `./gradlew :shared:assembleTrailMetricsSharedDebugXCFramework` step —
  the Xcode project's own Run Script build phase for this exists for local
  development inside Xcode.app, but isn't guaranteed to behave identically
  when `xcodebuild` is invoked directly from a CI shell in a fresh
  checkout with no prior Gradle daemon state.
  2026-10-18: CI runs `scripts/build-kmp-framework.sh` since the change
  "chore(ci): build the shared framework with scripts/build-kmp-framework.sh".

---

## Route feature: four SKIE/Kotlin-Native interop gotchas (relevant to Tracking next)

Discovered building the iOS Route feature (throwing suspend use cases +
CoreLocation). All four generalize to any future feature consuming
throwing suspend functions or CoreLocation from Swift — most directly,
the upcoming Tracking feature.

1. **A throwing `suspend fun` needs `@Throws` to be catchable, not just
   throwable.** A `suspend fun` returning a plain value (not `Result<T>`)
   must be annotated
   `@Throws(SomeException::class, CancellationException::class)` for
   Kotlin/Native to let Swift catch the exception normally — without it,
   any thrown exception crashes the process instead of being catchable.
   See `GetCurrentLocationUseCase.kt` and `GenerateClosedRouteUseCase.kt`
   (`domain/src/commonMain/.../usecase/`) for the annotation in place.

2. **Swift never sees the concrete exception type — unwrap `NSError`
   first.** Even with `@Throws`, Swift receives an `NSError` with domain
   `"KotlinException"`, with the real exception instance in
   `userInfo["KotlinException"]`. A direct `as? YourExceptionType` cast
   against the caught `Error`/`NSError` always fails silently; unwrap
   `userInfo["KotlinException"]` first, then cast that. See the
   `Error.underlyingRouteError` helper in
   `iosApp/Packages/Route/Sources/Route/RouteViewModel.swift`.

3. **CoreLocation authorization state needs one `CLLocationManager` owner
   per concern, not one per responsibility.** An earlier version had two
   separate instances — a Swift-side `LocationPermissionRequester` (its
   own `CLLocationManager`, just for `requestWhenInUseAuthorization()`)
   alongside the Kotlin-side `IosLocationRepositoryImpl`'s own manager for
   fetching location — which could race: a grant becoming visible to one
   instance's delegate before the other's `authorizationStatus` reflects
   it. Fix: deleted `LocationPermissionRequester.swift` entirely and
   consolidated permission request + authorization-change handling +
   location fetching into the single `CLLocationManager` already owned by
   `IosLocationRepositoryImpl.kt` (`data/src/iosMain/.../location/`).

4. **A gitignored `.xcconfig` referenced as a required
   `baseConfigurationReference` must exist before `xcodebuild` runs, even
   with a placeholder value.** `Secrets.xcconfig` is gitignored but wired
   into `project.pbxproj` as a required base configuration; CI must
   generate it (with a placeholder value — the actual value doesn't
   matter for the build to proceed) before invoking `xcodebuild`, or the
   build fails at settings-resolution, before any compilation happens.
   See the "Generate Secrets.xcconfig" step in `.github/workflows/ci.yml`.

---

## Tracking Live Activity: six ActivityKit/SwiftUI/SKIE gotchas

Discovered building the iOS Tracking screen and its Live Activity (Lock Screen
+ Dynamic Island, with a Stop button). The first three are ActivityKit/widget
extension behavior; the last two are SwiftUI navigation behavior that bit
Tracking but apply to any pushed screen fed by a Kotlin-side stream or value.

1. **ActivityKit's update budget (~1/sec) is enforced, and exceeding it can
   kill the process.** Calling `Activity.update()` on every location-driven
   state emission (several per second) got the app SIGKILLed mid-session —
   confirmed from the console: 16 rapid "Updating content for activity" lines
   immediately followed by "Debug session ended with code 9: killed". Fix:
   limit intermediate updates *inside the controller* (callers keep calling on
   every emission, unaware of the limit), while the first update of a session,
   Pause, Resume and `end()` are deliberately never held. The limit was once per
   second; since 2026-12-27 it is once per 5 seconds, and the newest state that
   came too soon is sent when they are over (why 5: "A Live Activity button's tap
   lost during an update of the Activity").
   See `TrackingLiveActivityController.swift`
   (`iosApp/Packages/Tracking/Sources/Tracking/`).

2. **A Live Activity button's `LiveActivityIntent` runs in the process of the
   target that has the intent type.** Built into the widget extension only, the
   Stop button's intent ran in the extension's process (simulator, 2026-11-16),
   which cannot reach the app's in-memory Kotlin `TrackingSessionManager`; the
   project then posted a Darwin notification that only a live app heard, so
   Stop did nothing for a terminated app. With the same type (name, title,
   description) also compiled into the app target, the system runs the app's
   copy in the app's process: the running one, or one it launches for the
   intent. `iosApp/TrailMetrics/StopTrackingIntent.swift` calls the Tracking
   package's `stopFromLiveActivity`, which calls
   `requestStopLiveOrStored()` (restoring the stored session first when the
   process was just launched). Stop pauses the session and opens the app with
   the stop sheet: the intent's `supportedModes` is `.foreground(.immediate)`,
   so the system brings the app to the front, or launches it, and performs the
   intent there. The session stays stored and the Live Activity stays; of the
   sheet's choices, Save and Discard end them and Resume does not. Because the intent runs in the app's
   own process, a shown tracking screen is not told by its own button: it
   follows the manager's `stopRequest`, and with no Tracking screen open the
   app opens one (`SavedSessionOfferModel.observeStopRequests()`). The intent
   can also run during the launch's restore and offer, in any order (a real
   device, 2026-11-28, when Stop still discarded: an Idle Tracking screen was
   left after a Stop): both publish the one `offer`, only one of them opens a
   screen, and an offer is neither published nor taken while the manager holds
   no session. After the
   owner's device check of 2026-11-29 the Darwin notification and its observer
   are removed; the widget's copy stays, with an empty `perform()`, only so
   its `Button(intent:)` compiles.
   Pause and Resume (`PauseTrackingIntent`, `ResumeTrackingIntent`) work the
   same way with `supportedModes` `.background`: the app stays where it is. A
   process launched for them has no Tracking screen and so no ViewModel, so
   `LiveActivityOwner` keeps the Live Activity up to date until a screen opens,
   and the intent waits for the update, because the process can be suspended
   right after it. With when-in-use authorization, location updates may start in
   the background only while the app counts as in use, so the recording holds a
   `CLBackgroundActivitySession` from its start to its end, pauses included:
   the system starts a new one only while the app is in the foreground
   (`CLBackgroundActivitySession.h`, iOS 27.3 SDK).

3. **A full-system hang on Stop was very likely the point-1 update burst,
   not a same-turn `end()` hazard.** Calling `Activity.end()` directly from
   the Darwin-notification observer (itself fired off the system's own
   button-tap handling) coincided with a full-system hang that needed a
   device restart. It was first "fixed" by decoupling `end()` into separately
   scheduled async work — a short `Task.sleep` before the call, on the
   notification-triggered path only — which made the hang stop and looked
   like a same-turn timing problem. Separately, a SIGKILL was later observed
   from `update()` bursts exceeding ActivityKit's rate budget (point 1).
   Once the update throttle was added and verified working, the delay was
   removed entirely and the hang did not recur across repeated testing. The
   most likely reading: the delay was masking the same rapid-update-burst
   root cause that throttling later fixed properly, not a separate,
   still-unexplained issue. Not proven with certainty — no test isolated
   the two causes — just strongly suggested by the delay coming out safely
   once throttling was in place. Lesson: when a delay/`sleep` "fixes" a
   system-level hang, treat it as a symptom patch and keep looking for what
   the delay is hiding; here, that was the update rate.

4. **A stream vended once from `init()` supports one live consumer — and
   SwiftUI's `.task` on a NavigationStack root gets cancelled and restarted.**
   `.task` on a root view is cancelled when a pushed screen covers it and
   restarted when that screen pops. A stored `let events: AsyncStream<...>`
   can only be consumed once over its lifetime, so the restarted `.task`'s
   `for await` loop over the already-cancelled stream exits immediately —
   silently, no crash, no error — and all further event delivery stops (the
   visible symptom: a second "Start Tracking" tap does nothing). Fix: expose
   a `makeEventsStream()` factory instead of a stored property, so each fresh
   `.task` attachment gets a genuinely new stream. See
   `RouteViewModel.swift` (`iosApp/Packages/Route/Sources/Route/`) and
   `TrackingViewModel.swift`, plus their call sites in `RouteView.swift` and
   `TrackingView.swift`.

5. **SKIE-bridged Kotlin data classes get structural `Hashable`/`Equatable`,
   which makes value-equal `NavigationPath` pushes a silent no-op.** Pushing
   an instance that's value-equal to the one just popped (same route data,
   second tap) is treated by the path's diffing as "no change", so
   `.navigationDestination(for:)`'s builder never runs again. Fix: push a
   small local Swift struct wrapping the payload with `let id = UUID()`, with
   `Hashable`/`Equatable` implemented on `id` alone and the payload's own
   equality ignored entirely. See `TrackingDestination` and
   `ActivityDetailsDestination` in `iosApp/TrailMetrics/ContentView.swift`.

6. **Force quitting does not end a Live Activity, and a stale date is shown
   when iOS decides, not at the date.** After a swipe-kill while Tracking, the
   orphaned Live Activity showed its stale content ("Tracking stopped") only 2
   to 3 minutes later on the owner's iPhone, with a 5 s and with a 120 s stale
   window alike. The app now ends its Live Activities in
   `applicationWillTerminate(_:)` (`TrailMetricsAppDelegate`,
   `LiveActivityTermination`: the ends run in a detached task, never on the
   main actor, and the terminating main thread waits at most 2 s). The owner's
   measurement (2026-11-29, launched from the home screen without the
   debugger, swipe-kill from the app switcher): Tracking, 4 runs, each logged
   "applicationWillTerminate: Live Activities ended, finished in time: true",
   the Live Activity was gone immediately, and the next launch offered the
   stored session with Resume; Paused and killed right after leaving the app
   (not yet suspended), gone immediately; Paused, then 3 minutes on the home
   screen with the phone locked (suspended), then killed: no callback, and the
   Live Activity keeps its Paused look (held timer, Stop) until the user taps
   Stop or opens the app, an accepted limitation (nothing on it is wrong). A
   locked phone cannot reach the app switcher, so there is no lock-screen
   kill. The 2 to 3 minute stale content now only covers a killed Tracking
   session that gets no callback (a crash, a system kill); the heartbeat and
   the stale window stay as that fallback (2 s and 5 s, since 2026-12-04 60 s
   and 120 s: the 5 s window showed nothing sooner).

---

## History/Details: three iOS persistence and UI gotchas

Discovered building the iOS History list and Activity Details screens
(including delete support). None are specific to History — each applies to
any screen that displays stored files, tappable image rows, or custom
overlay buttons.

1. **Never persist an absolute file path for something in the app container
   and trust it on read.** `ActivityRecord.snapshotFilePath` was stored as a
   full path into Application Support, but each reinstall mints a new
   container UUID (confirmed on-device) while carrying the existing files
   over under the same name — so the stored absolute path then points at a
   container that no longer exists. Fix: treat the stored value as a
   filename only, and re-join it against the *current* Application Support
   directory at read time; both display and deletion go through the same
   resolver (Kotlin's `SnapshotFileDeleter.resolve`, implemented by
   `IosSnapshotFileDeleter` in `data/src/iosMain`; the History package calls it
   through `SnapshotFile.swift`), and nothing about what's stored had to
   change. The path is originally captured in `MapSnapshotSaver.swift`
   (`iosApp/Packages/Tracking/Sources/Tracking/`).

2. **Live Text can silently swallow taps on an image inside a `Button`.**
   iOS's Live Text/Image Analysis auto-attaches to images containing
   recognizable text (a map snapshot's street labels here) and can intercept
   single-tap gestures meant for the `Button` the image sits in. There was
   no visible symptom to reason from — no frame overlap, and debug prints
   confirmed the row's id was captured correctly — so static analysis alone
   wouldn't have found it. Fix: `.allowsHitTesting(false)` on the raw image
   content specifically (not the surrounding view), which lets taps fall
   through to the button while the image still renders normally. See the
   `snapshot` view in `HistoryView.swift`.

3. **Align a custom button with a system one by replacing the system one and
   sharing a container — not by matching padding numbers.** Lining up a
   custom Delete button against `NavigationStack`'s default back chevron by
   tuning padding constants across two separately styled elements is
   fragile. Fix: hide the system nav bar, build a matching custom back
   button, and compose both in one `HStack` (with a `Spacer` between) so
   alignment is structural. See `DetailsView.swift`'s top bar, which mirrors Route's
   `topBar` in `RouteView.swift`.

---

## Xcode skipped the KMP build phase and linked a stale XCFramework

**Hazard.** After a Kotlin change, Xcode builds succeeded but the app ran
old Kotlin code. On #66, 9 of 15 Tracking XCTests failed locally because
the framework predated the change. CI was unaffected because it builds
clean.

**Cause.** There were two separate problems:

1. The "Build KMP Shared Framework" phase declared one Output File (the
   stamp) and no Input Files. Xcode treats a phase like that as up to date
   once its outputs exist, so it never ran again, and the script's own hash
   check never ran either. The hash also covered only `src/**/*.kt(s)`, so
   build-file and version-catalog changes were invisible.
2. Running the phase every build (`alwaysOutOfDate = 1`) was not enough.
   Xcode copies the XCFramework into `Build/Products` (`ProcessXCFramework`)
   and compiles every Swift package against it *before* the app target's
   phases run. A Gradle rebuild inside the phase only reached the build
   after it: always one build behind. Declaring the XCFramework as a phase
   output to force that order fails with "Cycle inside TrailMetrics".

**Fix.** The hash-gated script moved to `scripts/build-kmp-framework.sh`,
run from a Build pre-action on a shared `TrailMetrics` scheme. Pre-actions
run before Xcode plans the build, so a single build after a Kotlin change
links the new code. Xcode 26 logs pre-action output in the build log and
fails the build if the pre-action fails. The phase stays, set to always
run, as a safety net with `--build-phase`: if the pre-action didn't run
(e.g. a per-user scheme in `xcuserdata/` with the same name shadows the
shared one), the phase rebuilds and fails with "build again" instead of
linking stale code. The hash now covers Gradle build files and the version
catalog, it hashes content (not mtime), and the stamp is written only
after Gradle succeeds. The gate prebuilds through the same script. Proof
method: a public probe function added to a `domain` file, then
`grep` for it in `Headers/TrailMetricsShared.h` of both the XCFramework and
the `Build/Products/.../TrailMetricsShared.framework` copy that is actually
linked.

## detekt 1.23.8 exception rules: nothing to turn on (spike, 2026-10-22)

detekt runs without type resolution. Five exception rules are already on and report 0, because their name allow-list, `_|(ignore|expected).*`, accepts `_` (and any name starting with `ignore` or `expected`: `tm-robustness` E1, E2). `SuspendFunSwallowedCancellation` is off by default and did not fire on a known-bad `runCatching { suspendCall() }` fixture; nothing analyses `commonMain` with type resolution.
Decision: turn nothing on and keep `_` allowed: the `catch (_: Exception)` sites are boundaries that rethrow `CancellationException`. (The typed run exists since 2026-11-18: see "Typed detekt: a Kotlin 2.4 library call is unresolved".)

## Swift test wait helper: a 2 s default bound failed three times on CI

`waitUntil` (TestSupport) gave every wait a default `timeout` of 2 s. On a loaded CI runner a ViewModel's
fire-and-forget `Task` can need longer, so three tests failed with "Condition not met within 2.0 seconds"
on code that had not changed (`CI_FLAKES.md`: `ios-tracking-finish-failed-save-wait`,
`ios-route-pending-events-wait`, `ios-route-draft-read-wait`; the failed tests ran 14 to 30 s). A wait that
succeeds returns as soon as its condition holds, so a longer bound costs time only when a test fails. The
default is now `defaultWaitTimeout`, 10 s, the bound `tm-testing` gives the UI-test waits (D5).

Correction (2026-11-12): the 10 s default did not end these failures. `RouteViewModelDraftTests.test_failingRead_startsEmptyPlanWithoutErrorAndKeepsStoredRow` failed again with "Condition not met within 10.0 seconds" (33.1 s test, run 43204374961, green on re-run), so a longer bound alone is not the fix for that test; its flake-log entry `ios-route-draft-read-wait` is open again.


## Route UI tests: a real map long press as setup failed three times on CI (#169, 2026-10-18)

`RouteGenerateTwiceUITests` and `RouteGenerateThenResetUITests` added their three waypoints with a real long press on the
Google map. On CI's loaded runner a press was lost three times on `main` ("map press 1 of 3 did not add a waypoint: count 0,
expected 1"): the result bundle showed a blank map without tiles and no overlay, the app was responsive, and passing presses
took from 1.6 s to 42 s, so slowness alone did not explain it. The cause was never shown (`CI_FLAKES.md`,
`ios-ui-route-map-press-lost`). #169 moved the setup to a test-only seam (the probe's `uitest.probe.addWaypoint`, which calls
the map delegate's `didLongPressAt` with the same points) and kept the real press in one test of its own,
`RouteMapLongPressUITests`. Why: a test that needs a gesture only to reach its subject inherits every failure of the gesture as
its own; the gesture gets one test, the rest get a seam. No failure of these tests since, on CI until the UI jobs left it
(#309) or in 184 local runs from 2026-11-16 to 2026-12-03.

## Android instrumented tier: three UiAutomator gotchas (2026-11-15)

- **A node found in the notification shade can be stale at the click.** The emulator's mock location
  feed moves, so the service re-posts its notification with a new distance and the shade replaces its
  nodes: `UiObject2.click()` threw `StaleObjectException`. `LiveSessionRule.clickInShade` finds and taps
  inside one bounded poll, so a stale node is "not clickable yet" and the tap still happens once.
- **`pressHome()` returns before Home is on screen.** In about 20 full runs, 4 times the external Stop
  test's `am start` was followed by the launcher coming back to the front and `MainActivity` never was in
  front within 15 s (all four were the first test of the process). The cause is not proven; waiting for the
  Home package after `pressHome` (a positive signal before the next step) was followed by 20 green runs in a
  row. `UiDevice.launcherPackageName` answers the settings app on this image: resolve the Home activity with
  `cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME`.
- **A failure message built before the poll names the state at call time**, not at the deadline: pass the
  message as a lambda (`eventually({ "..." })`).

## `org.gradle.caching` stays off: a warm build cache restores test results instead of running them (2026-11-17)

Tried on four fresh clones of `main` (`5efe9131`) on the Apple M4 (16 GB), each running the gate's Gradle
commands in order under `scripts/heavy-run.sh`; the clone with the cache on had `org.gradle.caching=true` appended to
its own `gradle.properties` (the repository's file was not changed). Wall time per command:

| Clone | Build cache | detekt | lint | `allTests test` | `koverVerify` | `assembleDebug` | framework | Total | Tasks `FROM-CACHE` |
|---|---|---|---|---|---|---|---|---|---|
| off 1 | off | 7 s | 29 s | 43 s | 19 s | 20 s | 26 s | 144 s | 0 |
| off 2 | off | 16 s | 80 s | 61 s | 24 s | 46 s | 28 s | 255 s | 0 |
| on 1 | on, cold cache | 20 s | 74 s | 71 s | 32 s | 56 s | 27 s | 280 s | 47 |
| on 2 | on, warm cache from on 1 | 7 s | 14 s | 20 s | 7 s | 9 s | 20 s | 77 s | 238 |

The two clones with the cache off differ by 111 s with the same code, so a single run says little. The warm
clone is the fastest because 238 tasks came from the cache, among them the test tasks: with the same inputs a
test task is not run again, its stored result is restored. The gate exists to run the tests on every change, and a
restored result also hides a flaky test that would have failed. So the cache stays off (owner decision of
2026-11-17), and `gradle.properties` has no `org.gradle.caching` line. A cache for the compile and lint tasks
alone would need the test tasks excluded (`outputs.cacheIf { false }`), which this table does not measure.


## What a session loads at start, and what the gate prints (2026-11-17)

Measured on a copy of `main` at `821cbf00` (Apple M4, Sonnet 5.5). Numbers, not advice; the decisions taken from
them are in the PRs named below.

**Context at the start of a session** (a headless scratch session, `/context` after loading the skills through the
`Skill` tool; no auto-memory in the copy). A bare session is 19.4k tokens (system prompt 2.6k, tools 4.5k, deferred
tools 14.9k, agents 0.4k, `CLAUDE.md` 2k, skill list 3.9k, messages 6k). Loading `pr-workflow`, `agent-loop`,
`tm-android`, `tm-robustness` and `tm-testing` (an Android task) makes it 73.1k, so the skills are about 54k tokens.
The same with `tm-ios` instead of `tm-android` (an iOS task) is 81.3k, about 62k. Files that a task reads later
(`gate-steps.md`, `gate-enforcement.md`, `queue.md`, `subagents.md`) are not in these numbers.

**What the gate printed** (the five Gradle steps once each, `--console=plain`, warm daemon, lines / bytes as they
reached the terminal; the gate does not stop at a red step, so a red run prints all five):

| Run | Lines | Bytes |
|---|---|---|
| Green | 1,914 | 102,786 |
| One failing unit test (`domain`) | 1,541 | 89,959 |
| One compile error (`domain`) | 1,115 | 65,982 |
| One Detekt finding (`LongParameterList`) | about 1,541 | about 90,516 |

A whole green gate on a full classification printed 11,413 lines / 1,590,323 bytes (the iOS build, package tests and
UI tests are most of it), and a light one 2,674 lines / 163,167 bytes (the script self-tests are most of that).
After the filter of `chore/gate-output-filter` the same five Gradle steps print 5 lines / 1,211 bytes (green),
12 / 2,043 (Detekt finding), 23 / 2,811 (failing test) and 50 / 5,716 (compile error); the full logs are in
`~/agent-workspace/gate-logs/`.

A `println` in `domain` did not fail the plain `detekt` run (exit 0), and does not fail the typed run
(`detektTyped`) either: detekt 1.23.8 embeds Kotlin 2.0.21 and cannot resolve a call of a Kotlin 2.4
library function such as `println` (`config/detekt/detekt.yml`); `scripts/check-no-println.sh` checks it as text.

## Typed detekt: a Kotlin 2.4 library call is unresolved (2026-11-18)

detekt 1.23.8 embeds Kotlin 2.0.21 and the project compiles with Kotlin 2.4.10. On a planted file in `data`, run through
the typed task (`detektAndroidMain`), `ForbiddenMethodCall` fired for the Java method `java.lang.Thread.sleep` and did
not fire for `kotlin.io.println`, `kotlin.collections.listOf`, `kotlin.text.trim` or `kotlinx.coroutines.delay`: the
metadata of a Kotlin library function is not read, so the call stays unresolved and a rule that needs it stays silent
(or, for `RedundantSuspendModifier`, calls a function that awaits `delay` redundant). So `println` is not caught by
detekt, typed or not, and `scripts/check-no-println.sh` checks it as text. `SuspendFunSwallowedCancellation` did not
report a planted `runCatching { delay(1) }`; `UnsafeCast` cannot be shown firing, the compiler rejects the same casts
(`allWarningsAsErrors`). The rules that work (`InjectDispatcher`, `SleepInsteadOfDelay`, `GlobalCoroutineUsage`,
`CastToNullableType`, `LateinitUsage`, `ElseCaseInsteadOfExhaustiveWhen`, `ThrowingExceptionInMain`,
`NotImplementedDeclaration`) read the source text or the project's own types. The plugin's typed tasks read only the
android source set (`domain:detektAndroidMain` was `NO-SOURCE`) and none exists for the AGP built-in-Kotlin `androidApp`
modules, so `build.gradle.kts` adds `detektTypedCommonMain` / `detektTypedCommonTest` and `detektTypedDebug*`
(`config/detekt/detekt.yml` has the rules and their reasons; the board record `detekt-typed-rules-after-kotlin-2-4-support` waits for a
detekt release that reads Kotlin 2.4).

## The first epic run: a gate result read from a wrapper, a review that could not judge, a log that was cleared

The first epic (`route-completion-to-domain`, PR #364, run of 2026-11-20) found four places where the epic workflow relied on the
agent remembering a sentence. Each now refuses by a script (`scripts/epic/`, `scripts/gate-result.sh`), with the sentence kept as the reason.

- **A wrapper's exit code taken for the gate's.** Subtask S2's gate ran in the background as `( scripts/pre-push-check.sh > log; echo "GATE_EXIT $?" >> log )`.
  The harness reported the group's exit code, 0 (the `echo`'s), while the log's own line said `GATE_EXIT 1` (two Compose tests red).
  The merge into the integration branch went ahead on the 0, the agent saw the missing pass line in the same turn, undid the unpushed merge
  and logged a correction. Now the gate prints `GATE_EXIT <n> HEAD <sha>` itself, on every way out, and records the commit it passed in the git
  directory (`.gate-passed-heads`); `scripts/gate-result.sh` reads only that line (a wrapper's own `GATE_EXIT` has no HEAD field and is ignored),
  and `scripts/epic/merge-subtask.sh` refuses to merge a subtask whose head has no recorded pass (an integration unit passes `--gated-at`).
- **A subtask review that saw the whole epic.** `local-review-prepare.sh` took `origin/main` as the base. S5's reviewer got S1 to S4 in its diff, could not
  judge files S5 had not written, and answered "cannot judge" in a note (a board record of the review-base question, now removed). The script takes
  `--base feature/epic/<slug>`: the reviewer's `BASE` is the integration tip and `commits` and `diff` hold the subtask only.
- **Protected files the report did not name.** The last fix of the run (the owner's decision to move the service to `LifecycleService`) added a dependency in
  `gradle/libs.versions.toml` and `data/build.gradle.kts` and changed `tm-robustness/memory-and-leaks.md`; the epic PR's description named the plan and the
  CI-trigger script (which came in with `main`) but none of these. `scripts/epic/check-report.sh` lists the protected files of `main...HEAD` and fails when
  one is not in the text.
- **One log of a failure, cleared.** The locked-screen emulator runs of the notification fix: 36 runs, one never ended its session; each run began with `logcat -c`,
  so the full device log of that one run was gone by the next. `scripts/epic/keep-device-log.sh` keeps the log, the notification and the service dump in the run record.

## Moving a responsibility: two defects that passed every review and test of the first epic

The first epic (`route-completion-to-domain`, #364) moved "the route is completed" from the UI to `TrackingSessionManager` in `domain`. The manager
is a process-wide singleton and the UI's trackers were per screen, so the move changed who owned the state and what happened when the session ended.
Every local review (six), the CI reviewer, the gate and all CI jobs passed; the owner found both defects by running the app. The rule that came out of
it is `epic-orchestration`, `plan-format.md`, "Responsibilities moved", and `pr-review`, item 16.

- **State moved into a longer-lived owner, and nothing reset it** (question 1, lifetime). The Android and iOS trackers lived and died with a screen, so
  a new session started from a clean tracker. The manager's `routeProgress` lived as long as the process: after a session was cleared (a saved Finish) or discarded
  (Stop, notification Stop), the next screen showed the old progress. The owner saw it in his own device test on the epic PR (the fix, "no route progress while there is
  no session", `8b57554c`, reviewed and gated again as `5c43a831`: the manager resets its progress on `clearSession` and `discard`, with a red test per exit
  path). Events that end the holder's content: save, discard, Stop, notification Stop, restart, restore. The plan listed none of them next to `routeProgress`.
- **A decision moved, and a delay that hid a race went with it** (questions 2 and 3, ordering and outside resources). Before, the UI noticed the route end and stopped
  the session one state update later; the manager now ends it inside the location update and stops the foreground service at once. The one-update delay had hidden
  the order between two things on different threads: the service posted a notification for the last Tracking state on a worker thread while `onDestroy` cancelled
  the foreground notification on the main thread. With the delay gone the notification was posted after the cancel and stayed. The owner saw a notification left behind
  on the locked-screen route end; no JVM test reproduced it. On an emulator (the baseline, 12 runs per path, runs of more than 10 s because Android defers a foreground
  notification for 10 s): the route end left the notification in 12 of 12 screen-on runs and 11 of 12 locked runs, the other exit paths (in-app Stop, discard after the
  end, clear after the end, stop and discard) 12, 12, 12 and 10 of 12, the notification's Stop tap 1 of 6. Fix (`df29ff96`, then `e610efcc` after the owner moved the service
  to `LifecycleService`): the service observes on the main thread (`lifecycleScope`, so `onDestroy` and the last `notify` cannot interleave) and `onDestroy` removes the
  foreground notification. After: the route end 12 of 12 clean, the locked runs 36 with none left (one run in which the session never ended, kept for the run record), the five other paths 60
  of 60, the Stop tap 12 of 12, read from the system's notification list and location clients, not the app's own state. The plan's question 3 ("who releases the foreground
  notification, in what order, on every exit path") and question 4 ("on which thread does the code that is now called run") would have named it.
- **Tests that the plan had not named** stopped S2 and S4 twice: `TrackingSessionManagerPersistenceTest` (a fixture whose fix now completed the session) and, in S4's gate, two Compose
  tests that asserted a finish card that outlived the save (the old card followed a sticky `hasReachedDestination`). They were found by what they assert (the card after a save), not by a changed symbol.
  S2 and S4 were then one integration unit: S2 alone was red, because the two trackers co-existed until S4 removed the Android one. One plan name did not match the test that was written
  (`the session ends once, not at each later fix`: a native test name cannot hold a comma).

## Robolectric downloaded its Android framework jar in every CI run (2026-11-27)

Robolectric 4.14 does not ship the Android framework: the first test that needs an SDK level makes it download
`android-all-instrumented` for that level (about 190 MB for SDK 35) from Maven Central into the local Maven repository
(`~/.m2/repository/org/robolectric/android-all-instrumented`). On a developer machine that happens once. A CI runner starts
empty, so every Android job downloaded it again, and when the download failed every Robolectric test of the run failed with
"java.lang.AssertionError at MavenArtifactFetcher" caused by `java.io.IOException at HttpURLConnection`: 138 to 145 tests in
one stroke, while the PR's own run of the same head had passed (`CI_FLAKES.md`, `robolectric-artifact-download-failed`, three
push runs on `main` from 2026-11-16 to 2026-11-27). The fix (#402) caches that directory with `actions/cache`, keyed on the
Robolectric version, which names the jar it fetches; no retry. What it leaves: a cache miss (a version bump, an evicted
entry) still downloads once, and a new SDK level in a test's `@Config` is downloaded in each run until the version changes.

## A cache key that did not name the SDK levels kept them out of the cache (2026-12-06)

`actions/cache` saves only after a run that missed its exact key; an exact hit restores and never saves. #402's key named the
Robolectric version only, and its one entry (`robolectric-Linux-4.14`, 178 MiB) was saved when every test used SDK 35. When #490
added `@Config(sdk = [26, 35])` and cases for SDK 26, 27 and 28, every run hit that entry exactly, fetched the three missing jars
from Maven Central and threw them away; a network hiccup on the epic PR's run failed 13 of 24 `MetricTextsTest` runs (`CI_FLAKES.md`,
`robolectric-artifact-download-failed`, count 4). The fix (#501) adds the sorted SDK levels that the tests' `@Config(sdk = [...])`
name to the key (`robolectric-Linux-4.14-sdk-26-27-28-35`) and keeps the version's older entries as restore keys: a run with a new
level restores the newest entry of the same version, fetches only the new level, and saves the whole set under the new key; the
next run hits it exactly and fetches nothing. A cache key names everything the cached directory is expected to hold.

## Kotlin/Native read a restored Paused session as Idle (2026-11-27)

In `TrackingSessionManager.restore()` (Kotlin 2.4.10), changing the Finished branch of the `when` that maps the stored
state made the iOS target take a restored Paused session for Idle. That `when` is now the private function
`restoredState` in `TrackingSessionManager.kt`, which `restore()` calls; its comment carries the same warning. This is the smallest shape that fails; it was not cut
down to a standalone file:

```kotlin
val restored = when (val storedState = stored?.state) {
    null, TrackingState.Idle -> TrackingState.Idle
    is TrackingState.Tracking -> pausedState(storedState.metrics)
    is TrackingState.Paused -> pausedState(storedState.metrics)
    is TrackingState.Finished -> finishedState(storedState.metrics)   // was: storedState
}
if (stored != null && restored !is TrackingState.Idle) { /* set the session details */ }
```

- `pausedState` and `finishedState` are internal top-level functions that return `Paused` and `Finished`, each with a
  `copy` of the metrics.
- With the Finished branch returning `storedState`, all tests pass on both targets.
- With it calling `finishedState`, a debug print showed `restored=Paused(...) isIdle=true`. Four restore tests failed on
  `iosSimulatorArm64` only; the Android host passed them.
- The failure stayed with the call written inline (`TrackingState.Finished(storedState.metrics.copy(...))`), with the
  branches reordered (Finished first or last) and with `restored` given an explicit `TrackingState` type.
- What works: the `when` is left as it was, and a separate `.let { state -> if (state is TrackingState.Finished)
  finishedState(state.metrics) else state }` step follows it.

Before the next change to a branch of that `when`, or to any `when` whose result is then tested with `is` or `!is`, run
the iOS tests too (`:domain:iosSimulatorArm64Test`, or the gate's `allTests`): the Android host does not show the
failure. The cause in the compiler is not known, and no issue has been filed.

## A wait on one mirrored flow, then an assertion on another (2026-12-05)

`TrackingViewModelRouteCompletionTests.test_aDiscardedSession_leavesNoRouteProgressForTheNextScreen` failed once on CI (run
47532414319, `CI_FLAKES.md`, `ios-package-route-completion-discard-progress-race`) and passed on the same tree in another run.
It waited until `viewModel.trackingState` was Finished and then asserted `viewModel.routeProgress` was set. The view model
mirrors the two from separate flows of the manager (`observeTrackingState`, `observeRouteProgress`), each in its own task, so
the state can arrive first. The same test then waited on the manager's state being Idle and asserted its `routeProgress`
was cleared, while `clearSession` sets the state before it clears the progress.

A test waits for what it asserts: `waitUntil` names the property the next assertion reads (both, when it reads two
flows). A sweep of the Tracking view-model tests found no other case of the pattern.

## Generated String Catalog symbols work in an SPM package, for manual keys only; not adopted (2026-12-06)

Xcode can generate a Swift symbol for each String Catalog key (`Text(.caloriesPlaceholder)`,
`String(localized: .caloriesPlaceholder)`). The experiment (board record 71, scratch worktree of `main` e98b5459, Xcode 27.2,
iPhone 17 Pro simulator) used both forms in the `DesignSystem` package, one in its sources and one in a test asserting
`"-- kcal"`: `** TEST SUCCEEDED **`, 10 tests. No package setting was needed (the app's project already sets
`STRING_CATALOG_GENERATE_SYMBOLS = YES`), and the generated `GeneratedStringSymbols_Localizable.swift` reads
`Bundle.module` under `#if SWIFT_PACKAGE`, so a symbol resolves from the package's own catalog, which was the open question.
Two limits decided it: symbols exist only for keys whose `extractionState` is `manual` (3 in `DesignSystem`, none in
`History`, `Route` and `Tracking`, whose keys are the English text), and they are `internal` (a test needs `@testable import`).
Owner decision of 2026-12-06: not adopted. Adopting means rewriting every key and call site in four packages and running two
string styles side by side, for a gain that the two SwiftLint rules (`localized_text_without_bundle`,
`literal_text_in_view_initializer`) and the UI tests mostly cover already. The `tm-ios` "Strings" rule and the SwiftLint
rules stay as they are.

## The gate's self-test workers: a claim taken twice, removed instead of explained (2026-12-06)

The gate runs its script self-tests up to 8 at once (#497). Each worker took the next self-test by claiming its list index with
`mkdir "$state/claim-$i"`, which is atomic, so no index could run twice. In CI it did, four times (`CI_FLAKES.md`,
`tooling-gate-parallel-self-test-double-start`): the fake self-test `pass-2` started twice in the case that checks the runner.
It never failed in 800 local runs under load. The claim record added for it (#507) showed, at the fourth occurrence (run
47680419198), two workers claiming index 1 in the same second. The cause was not looked for (owner decision of 2026-12-06).
Instead #512 removed the shared claim: the split is fixed before any worker starts (worker w runs list positions w, w+jobs,
... in list order), and each worker writes only its own positions' files. The cost is balance: a worker whose positions hold
the slow self-tests ends last. That was measured with `--static` before and after (the PR gives the times). When a
synchronisation primitive that should be safe fails in one environment and the cause is out of reach, a design with nothing to
synchronise ends the question at a known price.

## A pause timed at a filter that started late (2026-12-06)

The self-test of `scripts/ios-ui-tests.sh` checks that its timestamp filter (`stamp_stream`, one `perl` process) names a
silence in xcodebuild's output: the producer wrote 6 lines, slept 0.4 s, wrote the rest, and the filter, with a 0.2 s gap,
had to print "output again after ... s without any". The filter measures the silence where it reads, and it starts together
with the producer. In CI run 47691802985 it read the first 6 lines about 0.23 s after they were written, so the 0.4 s pause
arrived as 0.171 s and no silence line was printed (`CI_FLAKES.md`, `tooling-ios-ui-tests-stamp-silence-late-filter`). Starting
the filter 0.3 s late made the old case fail every time. The fix (#514) makes the producer wait until the filter's output holds
line 6 before it pauses, and the check accepts a silence of any length. The general rule: a timed pause in a pipe is timed
from what the consumer has shown it has read, not from what the producer has written.

## A timed test that counted XCTest's recording of an issue (2026-12-06)

`WaitUntilCancellationTests` checks that a cancelled `waitUntil` ends promptly: it cancels the wait, expects the wait's
"cancelled" `XCTFail` with `XCTExpectFailure`, awaits the wait and asserts that under 10 s have passed. In the push run
47703345786 of `main` it failed with 30.14 s (`CI_FLAKES.md`, `ios-package-wait-until-cancel-expected-failure-recording-stall`),
although the log shows the wait reported its cancellation 0.2 ms after the test started: XCTest's line "matcher accepted"
came at once, its "Expected failure" line 30.4 s later. The wait's `XCTFail` returns only after XCTest has recorded the issue,
so the test's clock, read after `await wait.value`, counted that recording, which took under 25 ms in green runs and 30 s on
that runner. The fix (#517) stops the clock in the matcher, which XCTest calls before it records the issue, and keeps the
10 s bound; a wait that ignores its cancellation still fails it. The general rule: when a timed test's code under test calls
`XCTFail`, time it to the report (the matcher), not to the return of the code, because the time XCTest spends recording is
not the code's.

## A PR's head moves a moment after the push returns (2026-12-06)

On #518, `scripts/wait-for-checks.sh --review-first 518` was started right after a push and printed `SUPERSEDED 38b6ddc4...`,
the SHA just pushed; the same command run again worked. The wait takes the SHA it watches from its first read of the PR. That
read came at 22:29:23Z, and GitHub's first check suite for the pushed head is from 22:29:24Z: the push command had returned, but
the PR still showed the old head `0906f635`, so the wait watched the old head and saw the new one at its next read, 30 s later.
Had the old head's checks been finished, the wait would have reported them as the PR's. The fix (#520) is `--expect-head
<sha>`: the wait after a push names the pushed SHA (`agent-loop`, `watching-ci.md`), watches it from the start, and reads
the PR again while it shows another head (at most 4 reads, then `HEAD_NOT_ON_PR`). The general rule: after a write to a
remote service, wait on the value you wrote, not on the first value the service reads back.

## The local reviewer started in the root: a cd sent with the Agent call in one message (2026-12-07)

After #526 the local `pr-reviewer` runs from `.git/review-tree`, which holds the base's instruction files, and the
SubagentStop hook records only a review run there. Entry 7 of that day's queue was reviewed three times and never
recorded: the session sent `cd .git/review-tree` and the Agent call as parallel tool calls of one message, and the
transcripts of all three reviewers show `cwd` = the repository root, where they read the PR's own rule files. The hook
was right to refuse; #526's own review, with the `cd`, a `pwd` and the Agent call as separate turns, ran in the tree and
was recorded. The hook's reason went to its stderr on exit 0, which the session never sees, so the three refusals gave no
reason. Since then the hook stores the reason and `scripts/local-review-gate.sh check <sha>` prints it; `pr-review`,
"Orchestrator's part", step 2 says the `cd` is a turn of its own.

## A linked worktree keeps the session: the push after the local review stopped (2026-12-12)

The review tree was a linked worktree of the clone. When a session changes its directory into one, Claude Code (2.1.346) adds a
note to its context: "This is a git worktree ... Do NOT `cd` to the original repository root." The push hook needs the session in
the clone, where the gate's record is, so on #609 the run stopped after the review and asked the owner for the `cd`. Measured in a
scratch repository with one headless session each: after `cd .git/review-tree` (a linked worktree) the note came; after
`cd .git/review-clone` (a repository of its own in the same place) only the new directory was named. So
`scripts/local-review-prepare.sh` now makes the review tree as its own repository, with the clone's objects borrowed through
`objects/info/alternates`. Ruled out: starting the reviewer elsewhere without moving the session (the Agent tool's
parameters have no start directory) and starting it in the clone (it would load the PR's own rule files). Not tried: a hook that
moves the session; no hook of this repository does that.

## packageDebug on CI: an OutOfMemoryError behind "IncrementalSplitterRunnable" (2026-12-07)

The flake `android-package-debug-incremental-failure` (`CI_FLAKES.md`) failed `:androidApp:app:packageDebug` on `main`
four times with "A failure occurred while executing ...PackageAndroidArtifact$IncrementalSplitterRunnable" and, for the
first three, no cause line. With `--stacktrace --info` (added 2026-12-06), run 47828867527 showed it: "Caused by:
java.lang.OutOfMemoryError: Java heap space" in zipflinger's `Compressor.deflate`. The Android build job runs lint,
detekt, the tests and `assembleDebug` in one Gradle daemon with the repository's `-Xmx2048m`, and the packaging step
needed more. The fix (#529) is CI-only: a step before the job's first `./gradlew` writes `org.gradle.jvmargs=-Xmx4g`
and `kotlin.daemon.jvmargs=-Xmx2g` to `$GRADLE_USER_HOME/gradle.properties`, which Gradle reads over the project's
file and which sets the daemon's own JVM (`GRADLE_OPTS` reaches only the client). Setting the Kotlin daemon's heap
keeps it from copying the 4 GB. The local gate and the owner's machine keep `-Xmx2048m`: they never ran out.

## A Live Activity button's tap lost during an update of the Activity (2026-12-08)

`LiveActivityStopUITests`' background case (`CI_FLAKES.md`, `ios-ui-live-activity-background-stop-not-ended`) failed 13
times in the local gate with "The Live Activity was not ended" and passed on the next run each time. The question was
whether the Activity ended late or the Notification Center kept a stale entry of it; it was neither. The simulator log
of the failure of 2026-12-04 (`~/agent-workspace/keep-la-flake-20261204-simulator.log`, captured since #478) shows the
tap on Stop never became the intent (no `Handle action`, no `perform()`), and it landed 6 to 10 ms after an `Updating
activity` of the app: the Activity was being redrawn. The app then sent an update every 2 s (the heartbeat) even with
nothing new to show. Since #479 (a 60 s heartbeat, and no update whose shown content is unchanged) the test's scenario,
which has no location fixes, sends one update at the Resume and none after it within the test, and none of the 78 full
iOS UI runs since has failed. For a UI test that taps a Live Activity's button: keep the app from updating the
Activity in the moments around the tap; a wait after the tap does not help, because the lost tap never runs anything.

Measured on 2026-12-27 (iOS 26.5 simulator, a temporary UI test that taps Stop in the Notification Center while the
session records): of 224 taps 7 were lost, all 25 to 107 ms after a redraw of the Activity. Of the 15 taps up to 115 ms
after a redraw 7 were lost, of the 209 others none. The touch reaches the system (`presence: touching`), the renderer
logs no `Handle action`, and the app is never called, so no code of the app can catch it. By rate: 3 of 28 lost at 4
updates per second, 2 of 56 at 1 per second, 0 of 28 with no added update, and 2 of 112 with the 5 s limit
(`TrackingLiveActivityController`) and tap moments spread evenly over the 5 s. The losses are too few to compare the
rates with each other. Not tested on a device, where the system draws Live Activities too, so expect it there. A trap
of such a test: Pause and Resume update at once and start the 5 s again, so taps at a fixed time after Resume all
come at the same distance from a redraw; a first run lost 0 of 95 that way and showed nothing.

## An Android notification button's tap lost while the system swaps the custom views (2027-01-01)

The Android counterpart of the entry above. Pause in the tracking notification sometimes did nothing. For a custom view
in the decorated style, `Notification.java` sets `FLAG_REAPPLY_DISALLOWED`, so the system builds the views of every post
anew, even of an unchanged one, and a button that is down when they are swapped in loses its press. The service posted
on every location fix, each 3 s, and again two to four times around each button.

Measured on the Android 17 emulator with a moving position (`adb emu geo fix`) and `input swipe` on one spot as the
press; a delivered tap gives the service a new `lastStartId`. The swap comes about 300 ms after the post. Presses of
200 ms that began 200 and 250 ms after a post were lost, those that began 300 and 350 ms after it were not, and none of
the 7 presses far from a post, made in between, was lost. An earlier series of 8 presses of 340 ms that began up to
170 ms after a post lost all 8. One press of 80 ms at such a moment opened the app instead.

The app cannot see the press, so the loss can only be made rarer: `TrackingNotificationPace` posts new metrics at most
every 5 s and a change of state or button at once. It was 10 s at first; the owner chose fresher numbers and accepted a
few more lost taps (2027-01-01). How many are lost was measured at neither interval. Traps of such a measurement: with a
standing position nothing is posted and no tap is lost (0 of 8), and a press that opens the app closes the shade, so
every later press fails: check before each press that the shade has the focus, and mix in presses far from a post.

## An unanswered location alert outlives its app and the reset (2026-12-08)

The "use your location?" alert seen in the first Route UI test on CI (about 9 to 10 s into the test) came from an
earlier test, not from the Route screen: `LaunchUITests` launches the real app with the disclosure accepted, the real
location repository asks at launch, and nothing answered the alert. Terminating the app and
`resetAuthorizationStatus(for: .location)` did not take it down: the next test, on fakes that never ask, met it
(`LaunchUITests` then `RouteGenerateTwiceUITests` failed; the Route class alone passed). So every test that runs the
real app answers the alert (`Springboard.answerLocationAlertWithDontAllow()`), and the Route tests reset the location
answer before launch and fail with the alert's label if one still comes up (`launchedRouteScenario(_:)`).

## A cache that only a passing job saves keeps a fetch failing (2026-12-08)

Robolectric fetches each Android SDK level's framework jar the first time a test needs it, and the Android job cached them
with `actions/cache`, which saves only after a successful job. When a new SDK level came in (#501), the first run fetched
three levels and failed on one; nothing was saved, so every following run fetched all three again until a run passed
(`CI_FLAKES.md`, `robolectric-artifact-download-failed`, count 5). Saving with `actions/cache/save` under `if: always()` is
not enough: an exact key hit never saves again, so an incomplete set saved under the final key would stay incomplete. The job
now restores by prefix only, saves under a key that ends with a hash of the jars present, and saves only when that set
changed in the run, failed runs included.

## An incremental Xcode build can keep a package's old resource bundle (2026-12-13)

The Release smoke test of `main` crashed at launch in `TrailColorRole.uiColor` (1996550b): the color was not in the bundle.
The code was right. The test built in the shared derived data, where the last Release build was from before the color
tokens. Xcode (27B52) built the new `DesignSystem_DesignSystem.bundle` with its `Assets.car` in the products folder, but ran no
copy step for it, so the app still held the bundle of 9 December, which had no asset catalog. The same commit passed from an
empty build folder. So `scripts/ios-ui-tests.sh --release-smoke` now builds into its own derived data and empties its build
folder first (a whole run takes about 2 minutes), and the release steps clean before the Archive
(`docs/release/ios-app-store.md`, section 5). To tell the two apart: compare the dates and the content of
`<Products>/<Package>_<Target>.bundle` and of the copy inside the `.app`.

## The Play Store updates Play services during a UI run (2026-12-23)

The Android UI tests start their emulator from wiped data on an image with the Play Store. The Play Store then updates Google Play
services by itself, in the runs of 2026-12-23 about a minute after the boot. The Maps SDK loads its code from Play services: after the
update its loader ends the app's process (`DynamiteLoaderV2Impl: Module config changed, forcing restart`, then
`Sending signal. PID: <app> SIG: 9`), and the test run says only "Process crashed", with no exception of the app. It looks like a crash
of the change under test. So `scripts/android-ui-tests.sh` switches the Play Store off right after the boot, as
`scripts/perf/android-tracking-2h.sh` does. To tell the two apart, search the kept device log for `forcing restart`.

## A collector of a StateFlow can miss a state that is left at once (2026-12-25)

`SessionEndedNotifier` on iOS posts its notification in one task and watched `currentState` for "was Finished, is not any more" in
another. A `StateFlow` keeps only its latest value, so a session that leaves Finished before the watching task runs shows it Idle and
Idle again, and nothing is removed. The state can also be left while the system still adds the notification: the removal then comes
first and the notification stays. So the notifier starts a new watch after each post, which counts as "was Finished" and gets the
current state first. A collector that must see a change starts from what it already knows, not from what it hopes to observe.
Android's notifier had the same gap; there each post starts its own wait for the session to leave Finished.

## A StateFlow drops a request that equals the last one (2026-12-30)

`RepeatRouteRequests` hands a route from Detail to the Route screen in a `StateFlow`, and the screen takes it by setting the state back
to null. When the same route was requested again before the collector read that null, the new value equalled the last one it had got, so
the `StateFlow` delivered nothing and the request stayed pending. A test failed for it once in 300 runs. A state that carries requests
needs values that differ for every request: `RepeatedRoute` is therefore a class and not a data class, so it equals only itself.

## Android's Maps SDK aims a camera move with the view and the padding from before the move (2026-12-26)

After a tap on "3D" the user's location rested beside its place on Tracking, until the next fix came. The SDK's own camera looks at
the middle of the whole map, not at the target. It gets from the asked target to that middle by the way between the two as it is when
the move is asked for: in the old view, with the old padding. So a move that also turns or tilts the map, or that comes with another
padding, ends beside its target. A padding set later moves nothing on the screen, but the map then reports another target, and
Compose's `CameraPositionState` does not hear of it: read `GoogleMap.cameraPosition`.

`positionToAskFor` (`TrackingMapLayout.kt`) asks for another target, so that the move ends in the right place. It makes up for the
tilt but not for the perspective: some dp in a frame of a quick turn, and the location rests at about 71 % of the height in 3D instead
of the 68 % the layout aims at. Measured on the emulator (API 37) with Google Play services' Maps, not documented by Google:
`TrackingMapViewSwitchTest` turns red if it changes. The JVM tests had missed the defect because the fake map knew no padding; the
fake (`MovingCamera`) follows the measured rule now. The iOS SDK was not measured for this.
