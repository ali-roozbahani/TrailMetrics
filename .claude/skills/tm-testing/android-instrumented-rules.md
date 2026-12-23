# Rules for `androidTest` (a flake is a failed rule)

Moved from `SKILL.md`, word for word except the references that now name this skill's files: the sub-section "Rules for `androidTest` (a flake is a failed rule)". The rules are unchanged; they are still cited as `tm-testing`, "Rules for `androidTest`".

### Rules for `androidTest` (a flake is a failed rule)

- **Run.** `scripts/android-ui-tests.sh [--tests <class>]`: a dedicated AVD of its own (`TrailMetrics_UITest`,
  headless, its own port, `ANDROID_SERIAL` pinned). The developer's emulator (`Pixel_10` or any other) is
  never started, wiped or installed on; never run `connectedDebugAndroidTest` by hand against whatever device
  is attached.
  The script switches the Play Store off on its own emulator: a Play services update during the tests ends the app's process.
  It stops with exit 2 before the emulator starts when `MAPS_API_KEY` is empty or missing, and never prints the key.
- **Names** are camelCase, not backtick sentences (a name with a space does not dex below API 30; `minSdk` is 26).
  Other naming as elsewhere.
- **Find nodes by visible text** (`By.text`, `By.textContains`, `By.desc`). A `testTag` is a production
  change, only when nothing else identifies the node.
- **Waits are bounded polls**: `device.wait(Until..., WAIT_MS)` or `LiveSessionRule.eventually(message) { }`
  (a deadline and a failure message that names what never happened). No fixed sleep; the poll interval inside
  the bounded loop is the only one. For an absence, wait for a positive signal first (the Activity is on
  screen), then assert it. After `pressHome` wait for the Home package before the next step (`LiveSessionRule`
  does); a failure message that names a state is a lambda, built at the deadline.
- **Isolation.** One real tracking session per test, started and discarded by `LiveSessionRule`
  (`manager.discard()` in `after`), so no test leaves a live or stored session: the real graph is shared by
  every test of the process. A test never depends on another or on device state; a scenario that needs a
  process boundary is not an ordinary test (it belongs to a host-driven design of its own).
- **Launch seam (owner decision of 2026-12-08).** A flow test across screens on fake inputs applies `FakeEdgesRule`
  (`androidTest/.../seam/`): it restarts the app's real Koin graph (`trailMetricsAppModules`, the list
  `TrailMetricsApplication` uses) with fakes only at the edges (`FakeEdges`: location, directions, and the in-memory
  history, session and route-draft stores), and starts the real graph again after the test and checks that the edges
  resolve to their production classes; it closes the stopped graph's Room database before each stop. The test closes its
  Activity inside the test (`ActivityScenario` in `use`), so nothing built on the fakes outlives it.
  `HistoryToDetailsFlowTest` is the first. A test that needs the real graph does not apply the rule.
- **Host-driven exception (owner decision of 2026-11-29).** The one scenario that needs a process boundary is
  `ProcessDeathPlanPhase1Test` and `ProcessDeathPlanPhase2Test` (the Route plan survives the start of tracking and a dead
  process). Both carry `@HostDrivenPhase`, which the normal run excludes (`notAnnotation`). Only the host-driven
  block of `scripts/android-ui-tests.sh` runs them: one install, phase 1 and phase 2 with `adb shell am
  instrument`, `am force-stop` from the host between them, the state in the app's Room database, and phase 2's
  `@After` clears it. No retry, no Orchestrator, no reinstall between the phases. A new scenario of this kind needs
  the owner's approval like this one.
- **On-demand screenshots (epic route-redesign, S2).** `RouteSpecScreenshotTest` (seam) takes the Route spec's
  screenshots; it runs only with the instrumentation argument `routeSpecScreenshots=true`
  (`ORG_GRADLE_PROJECT_android.testInstrumentationRunnerArguments.routeSpecScreenshots=true`), and the gate's run does
  not set it.
- **Permissions** are granted in the test (`uiAutomation.grantRuntimePermission`), not by the host.
- **Red first, once.** Check in the working tree that the test fails when the guarded behavior breaks (revert
  the fix or remove the guard) and write the red evidence in a commit message. A fix that spans modules is reverted
  across all of them (`MainActivity` and `TrackingService` for #301).
- **No retries**: no `@Ignore`, no `assumeTrue` to skip, no Orchestrator or Gradle retry. Red is red; a failure
  without a related change is logged in `CI_FLAKES.md` (`pr-workflow`, "Flake log"): a run that fails and then
  passes is detected and counted by `scripts/ui-flake.sh` ("Local UI flakes").
- **On-demand screenshot class: the one exception to "no `assumeTrue` to skip"** (owner decision of 2026-12-22, which
  weakens that rule). A class that only takes screenshots and is run on demand (`RouteSpecScreenshotTest`) may skip
  itself as a whole, in its outermost rule (`order = 0`), unless its explicit flag is set: an instrumentation argument
  that only an on-demand run sets. Never a skip of single tests, never one that depends on a test's result or on the
  state of the device or emulator, and never in a class that checks behavior for the gate.
