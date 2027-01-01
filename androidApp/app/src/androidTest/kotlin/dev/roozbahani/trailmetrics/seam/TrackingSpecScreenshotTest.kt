package dev.roozbahani.trailmetrics.seam

import android.Manifest
import android.graphics.Rect
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import dev.roozbahani.trailmetrics.MainActivity
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.FlowCollector
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.getAndUpdate
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TestRule
import org.junit.runner.RunWith
import org.junit.runners.model.Statement
import org.koin.core.context.GlobalContext
import org.koin.core.context.loadKoinModules
import org.koin.dsl.module
import kotlin.test.assertNotNull
import kotlin.test.fail

/**
 * The screenshots of the eleven states of design/tracking/spec.md on Android, light and dark, portrait and landscape,
 * and six of them at font scale 2: screenshot-only, run on demand, as [RouteSpecScreenshotTest] (Tracking redesign epic
 * S3, D13). Without the instrumentation argument `trackingSpecScreenshots=true` every test skips itself. On demand,
 * from the repository root:
 *
 *     env 'ORG_GRADLE_PROJECT_android.testInstrumentationRunnerArguments.trackingSpecScreenshots=true' \
 *       scripts/heavy-run.sh scripts/android-ui-tests.sh \
 *       --tests dev.roozbahani.trailmetrics.seam.TrackingSpecScreenshotTest
 *
 * Gradle copies the pictures to `androidApp/app/build/outputs/connected_android_test_additional_output/` as
 * `android-<theme>[-large][-landscape]-<state>.png`, the state as the spec's id (`tracking.paused`).
 *
 * Two flows on [FakeEdgesRule]'s graph. A session from Route's Start waits for its first fix, cannot start, and after
 * another Start is stopped under 200 m. A stored run of 1.8 km along a planned route is offered at the launch, records
 * on after Resume, leaves its route after the second one and completes it after the last ([ScriptedLocation]). The
 * phone is turned once the Tracking screen is open. The theme is the system's night mode, the large text the system's
 * font scale; they and the turn are undone after each test.
 */
@RunWith(AndroidJUnit4::class)
class TrackingSpecScreenshotTest {

    @get:Rule(order = 0)
    val onDemand = TestRule { base, _ ->
        object : Statement() {
            override fun evaluate() {
                assumeTrue(
                    "Screenshot-only class, run on demand with the instrumentation argument $ON_DEMAND_ARGUMENT=true",
                    InstrumentationRegistry.getArguments().getString(ON_DEMAND_ARGUMENT) == "true"
                )
                base.evaluate()
            }
        }
    }

    @get:Rule(order = 1)
    val fakeEdges = FakeEdgesRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val device: UiDevice = UiDevice.getInstance(instrumentation)
    private val packageName: String = instrumentation.targetContext.packageName
    private val density: Float = instrumentation.targetContext.resources.displayMetrics.density
    private val manager: TrackingSessionManager get() = GlobalContext.get().get()

    private var look = Look(dark = false, landscape = false, large = false)

    @After
    fun endSessionAndSystemBack() {
        try {
            // Its service must not outlive the fakes it runs on.
            runBlocking { manager.discard() }
        } finally {
            if (look.landscape) {
                device.setOrientationNatural()
                device.unfreezeRotation()
            }
            if (look.dark) device.executeShellCommand("cmd uimode night no")
            if (look.large) setFontScale(DEFAULT_FONT_SCALE)
        }
    }

    @Test
    fun lightStart() = startStates(Look(dark = false, landscape = false))

    @Test
    fun darkStart() = startStates(Look(dark = true, landscape = false))

    @Test
    fun lightLandscapeStart() = startStates(Look(dark = false, landscape = true))

    @Test
    fun darkLandscapeStart() = startStates(Look(dark = true, landscape = true))

    @Test
    fun lightSession() = sessionStates(Look(dark = false, landscape = false))

    @Test
    fun darkSession() = sessionStates(Look(dark = true, landscape = false))

    @Test
    fun lightLandscapeSession() = sessionStates(Look(dark = false, landscape = true))

    @Test
    fun darkLandscapeSession() = sessionStates(Look(dark = true, landscape = true))

    @Test
    fun lightLargeSession() = sessionStates(Look(dark = false, landscape = false, large = true))

    @Test
    fun darkLargeSession() = sessionStates(Look(dark = true, landscape = false, large = true))

    @Test
    fun lightLargeLandscapeSession() = sessionStates(Look(dark = false, landscape = true, large = true))

    @Test
    fun darkLargeLandscapeSession() = sessionStates(Look(dark = true, landscape = true, large = true))

    /** tracking.waiting, tracking.not-started and tracking.stop-sheet-short. */
    private fun startStates(look: Look) {
        val location = ScriptedLocation(
            { awaitRelease ->
                awaitRelease()
                repeat(UPDATES_OF_AN_ISSUE) { emit(LocationUpdate.Unavailable(RouteError.LocationUnavailable())) }
            },
            { emit(fix(RECORDED_PATH.first(), accuracyMeters = 5f)) }
        )
        launchApp(look, location) {
            waitFor(By.text("Running"), "no activity type Running").click()
            waitFor(By.text("Start").enabled(true), "Route offers no Start").click()
            waitFor(By.text("Pause"), "the Tracking screen is not shown")
            turn()
            waitFor(By.text("Finding your location…"), "no tracking.waiting chip")
            shot("tracking.waiting")

            location.release()
            waitFor(By.text("Unable to retrieve your current location"), "no tracking.not-started message")
            shot("tracking.not-started")

            waitFor(By.text("Start"), "tracking.not-started has no Start").click()
            waitUntil("the first fix did not come") { trackingMetrics()?.currentSpeedMetersPerSecond != null }
            waitFor(By.text("Stop"), "no Stop").click()
            waitFor(By.textContains("to save."), "no tracking.stop-sheet-short line")
            shot("tracking.stop-sheet-short")
        }
    }

    /** The other eight states; at large text without tracking.recording-3d and tracking.off-route. */
    private fun sessionStates(look: Look) {
        runBlocking { fakeEdges.edges.trackingSessionStore.save(STORED_SESSION) }
        val offRoute = FIXES_OFF_ROUTE.takeUnless { look.large }
        val location = ScriptedLocation(*listOfNotNull(FIXES_AHEAD, offRoute, FIXES_TO_THE_END).toScripts())
        launchApp(look, location) {
            waitFor(By.text("Resume"), "the stored session is not offered")
            turn()
            waitFor(By.text("Resume"), "no Resume after the turn").click()
            waitUntil("the session does not record on") { trackingMetrics()?.path?.last() == FIXES_AHEAD.last() }
            waitFor(By.text("Pause"), "no Pause")
            shot("tracking.recording-2d")
            if (!look.large) {
                waitFor(By.desc("Switch to 3D"), "no 3D button").click()
                waitFor(By.desc("Switch to 2D"), "the view did not switch to 3D")
                shot("tracking.recording-3d")
                waitFor(By.desc("Switch to 2D"), "no 2D button").click()
                waitFor(By.desc("Switch to 3D"), "the view did not switch to 2D")
            }
            panMap()
            shot("tracking.map-moved")
            waitFor(By.text("Re-center"), "no Re-center").click()
            waitFor(By.text("Pause"), "no Pause").click()
            waitFor(By.text("Paused"), "no tracking.paused chip")
            shot("tracking.paused")
            if (look.large && look.landscape) mapMovedOverStackedControls()
            if (!look.large) offRoute()
            stopSheetAndCompleted()
        }
    }

    /** From tracking.paused and back to it. */
    private fun offRoute() {
        waitFor(By.text("Resume"), "no Resume").click()
        waitUntil("the session did not leave the route") { trackingMetrics()?.path?.last() == FIXES_OFF_ROUTE.last() }
        waitFor(By.text("Pause"), "no Pause")
        shot("tracking.off-route")
        waitFor(By.text("Pause"), "no Pause").click()
        waitFor(By.text("Paused"), "the session is not paused off the route")
    }

    /** Resume and Stop are stacked at this size, which leaves Re-center the least room of all looks. */
    private fun mapMovedOverStackedControls() {
        panMap()
        shot("tracking.map-moved-paused")
        waitFor(By.text("Re-center"), "no Re-center").click()
        gone(By.text("Re-center"), "Re-center did not follow again")
    }

    private fun stopSheetAndCompleted() {
        waitFor(By.text("Stop"), "no Stop").click()
        waitFor(By.text("Save"), "no tracking.stop-sheet")
        shot("tracking.stop-sheet")
        // Large text: Discard can be below the sheet's edge.
        if (device.findFresh(By.text("Discard")) == null) {
            device.swipe(centerX(), device.displayHeight * 4 / 5, centerX(), device.displayHeight / 4, SWIPE_STEPS)
        }
        waitFor(By.text("Discard"), "no Discard in the sheet").click()
        waitFor(By.text("Discard this recording?"), "no tracking.discard-confirm")
        shot("tracking.discard-confirm")
        waitFor(By.text("Cancel"), "no Cancel").click()
        gone(By.text("Discard this recording?"), "Cancel did not close the question")
        // Back closes the sheet; the paused screen under it has the one Resume that is left.
        device.pressBack()
        gone(By.text("Stop tracking?"), "Back did not close the sheet")
        waitFor(By.text("Resume"), "no Resume").click()
        waitFor(By.text("Finish"), "no tracking.completed card")
        shot("tracking.completed")
    }

    /**
     * Drags the map where nothing covers it. In landscape that is the strip between Back and the logo at the left and
     * the controls at the right, under the card, also at large text.
     */
    private fun panMap() {
        val (from, to) = if (look.landscape) LANDSCAPE_PAN else PORTRAIT_PAN
        device.swipe(
            (device.displayWidth * from.first).toInt(), (device.displayHeight * from.second).toInt(),
            (device.displayWidth * to.first).toInt(), (device.displayHeight * to.second).toInt(),
            SWIPE_STEPS
        )
        waitFor(By.text("Re-center"), "the map did not move by hand")
    }

    private fun launchApp(look: Look, location: ScriptedLocation, steps: () -> Unit) {
        this.look = look
        loadKoinModules(
            module {
                single<LocationRepository> { location }
                single<UserProfileRepository> { SavedProfile() }
                single<MapViewModeRepository> { InMemoryMapViewMode() }
            }
        )
        listOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
            Manifest.permission.POST_NOTIFICATIONS
        ).forEach { instrumentation.uiAutomation.grantRuntimePermission(packageName, it) }
        if (look.dark) device.executeShellCommand("cmd uimode night yes")
        if (look.large) setFontScale(LARGE_FONT_SCALE)
        ActivityScenario.launch(MainActivity::class.java).use { steps() }
    }

    private fun turn() {
        if (!look.landscape) return
        device.setOrientationLandscape()
        waitUntil("the screen did not turn") { device.displayWidth > device.displayHeight }
        waitFor(By.desc("Back"), "the Tracking screen is not shown after the turn")
    }

    private fun setFontScale(scale: Float) {
        device.executeShellCommand("settings put system font_scale $scale")
        // The setting reaches the process as a configuration change: wait for it before the next Activity.
        waitUntil("the font scale $scale did not reach the app") {
            instrumentation.targetContext.resources.configuration.fontScale == scale
        }
    }

    private fun trackingMetrics(): TrackingMetrics? = (manager.currentState.value as? TrackingState.Tracking)?.metrics

    private fun centerX() = device.displayWidth / 2

    /** Waits until the picture has settled and writes it with `screencap`. */
    private fun shot(state: String) {
        val name = look.fileName(state)
        waitUntilSettled(name)
        val folder = assertNotNull(outputFolder(), "no $OUTPUT_ARGUMENT argument: Gradle copies nothing back")
        device.executeShellCommand("mkdir -p $folder")
        device.executeShellCommand("screencap -p $folder/$name.png")
    }

    /**
     * No pixel under the time cell, which ticks every second, has changed for [SETTLED_MS]: longer than the pause
     * between two map tiles that load.
     */
    private fun waitUntilSettled(name: String) {
        val area = Rect(0, device.displayHeight * 2 / 5, device.displayWidth, device.displayHeight)
        val deadline = System.currentTimeMillis() + SETTLE_DEADLINE_MS
        var last = capture()
        var sameSince = System.currentTimeMillis()
        while (System.currentTimeMillis() - sameSince < SETTLED_MS) {
            if (System.currentTimeMillis() > deadline) failWithPicture("$name did not settle")
            val next = capture()
            if (!next.isSame(last, area)) sameSince = System.currentTimeMillis()
            last = next
        }
    }

    private fun capture() =
        ScreenPixels(checkNotNull(instrumentation.uiAutomation.takeScreenshot()) { "no screenshot" }, density)

    private fun waitFor(selector: BySelector, message: String): UiObject2 =
        device.waitForFresh(selector.pkg(packageName), WAIT_MS) ?: failWithPicture(message)

    private fun gone(selector: BySelector, message: String) {
        if (!device.waitUntilGoneFresh(selector.pkg(packageName), WAIT_MS)) failWithPicture(message)
    }

    private fun waitUntil(message: String, condition: () -> Boolean) {
        val deadline = System.currentTimeMillis() + WAIT_MS
        while (!condition()) {
            if (System.currentTimeMillis() > deadline) failWithPicture(message)
            device.waitForIdle()
        }
    }

    private fun failWithPicture(message: String): Nothing {
        val file = "failed-" + look.fileName(message.replace(Regex("[^A-Za-z0-9.-]"), "_"))
        outputFolder()?.let {
            device.executeShellCommand("mkdir -p $it")
            device.executeShellCommand("screencap -p $it/$file.png")
        }
        fail(message)
    }

    private fun outputFolder(): String? = InstrumentationRegistry.getArguments().getString(OUTPUT_ARGUMENT)

    private data class Look(val dark: Boolean, val landscape: Boolean, val large: Boolean = false) {
        fun fileName(state: String) = listOfNotNull(
            "android",
            if (dark) "dark" else "light",
            "large".takeIf { large },
            "landscape".takeIf { landscape },
            state
        ).joinToString("-")
    }

    /**
     * At the start of the route. Each collection of the updates (every start and every Resume makes one) runs the next
     * of [collections] and then stays open; the argument of a script waits until [release].
     */
    private class ScriptedLocation(
        private vararg val collections:
        suspend FlowCollector<LocationUpdate>.(awaitRelease: suspend () -> Unit) -> Unit
    ) : LocationRepository {
        private val gate = CompletableDeferred<Unit>()
        private val collected = MutableStateFlow(0)

        fun release() {
            gate.complete(Unit)
        }

        override suspend fun getCurrentLocation(): Result<Coordinates> = Result.success(RECORDED_PATH.first())

        override fun observeLocationUpdates(): Flow<LocationUpdate> = flow {
            collections.getOrNull(collected.getAndUpdate { it + 1 })?.invoke(this) { gate.await() }
            awaitCancellation()
        }
    }

    private fun List<List<Coordinates>>.toScripts() =
        map<_, suspend FlowCollector<LocationUpdate>.(suspend () -> Unit) -> Unit> { fixes ->
            {
                fixes.forEach { emit(fix(it)) }
                // One more at the last place, whose accuracy lets the app show the speed it reports.
                emit(fix(fixes.last(), accuracyMeters = 5f))
            }
        }.toTypedArray()

    private class SavedProfile : UserProfileRepository {
        override suspend fun getUserProfile(): UserProfile = UserProfile(weightKg = 70.0)

        override suspend fun saveUserProfile(userProfile: UserProfile) = Unit
    }

    /** 2D at every launch, and nothing stored on the device. */
    private class InMemoryMapViewMode : MapViewModeRepository {
        private val mode = MutableStateFlow<MapViewMode?>(MapViewMode.TwoD)
        override val mapViewMode: StateFlow<MapViewMode?> = mode

        override suspend fun setMapViewMode(mode: MapViewMode) {
            this.mode.value = mode
        }
    }

    private companion object {
        const val ON_DEMAND_ARGUMENT = "trackingSpecScreenshots"
        const val OUTPUT_ARGUMENT = "additionalTestOutputDir"
        const val WAIT_MS = 15_000L
        const val SETTLE_DEADLINE_MS = 30_000L
        const val SETTLED_MS = 1_500L
        const val SWIPE_STEPS = 40
        const val LARGE_FONT_SCALE = 2.0f
        const val DEFAULT_FONT_SCALE = 1.0f

        /** `TrackingSessionManager` reports a location issue after this many unavailable updates in a row. */
        const val UPDATES_OF_AN_ISSUE = 3

        /** From and to, as fractions of the screen's width and height. */
        val PORTRAIT_PAN = (0.3f to 0.5f) to (0.6f to 0.6f)
        val LANDSCAPE_PAN = (0.2f to 0.72f) to (0.38f to 0.66f)

        /**
         * Without an accuracy: the fixes of a script come at once, and with one they would be jumps, not steps. The app
         * then computes the speed from the time between them, which is next to none.
         */
        fun fix(at: Coordinates, accuracyMeters: Float? = null) =
            LocationUpdate.Success(at, speedMetersPerSecond = 2.8f, accuracyMeters = accuracyMeters)

        // The same run as shared-uitest's `UiTestFixtures.plannedSession`, so both apps' pictures show the same.
        val PLANNED_ROUTE = listOf(
            Coordinates(52.5125, 13.3470),
            Coordinates(52.5131, 13.3502),
            Coordinates(52.5136, 13.3535),
            Coordinates(52.5141, 13.3568),
            Coordinates(52.5143, 13.3596),
            Coordinates(52.5129, 13.3608),
            Coordinates(52.5112, 13.3612),
            Coordinates(52.5101, 13.3588),
            Coordinates(52.5097, 13.3560),
            Coordinates(52.5099, 13.3530),
            Coordinates(52.5105, 13.3505),
            Coordinates(52.5113, 13.3486),
            Coordinates(52.5120, 13.3475),
            Coordinates(52.5125, 13.3470)
        )

        /** Up to 59 m beside [PLANNED_ROUTE]: the map shows it on the route where it is near, else beside it. */
        val RECORDED_PATH = listOf(
            Coordinates(52.51250, 13.34700),
            Coordinates(52.51278, 13.34872),
            Coordinates(52.51299, 13.35063),
            Coordinates(52.51316, 13.35222),
            Coordinates(52.51344, 13.35360),
            Coordinates(52.51379, 13.35513),
            Coordinates(52.51410, 13.35680),
            Coordinates(52.51409, 13.35801),
            Coordinates(52.51402, 13.35899),
            Coordinates(52.51338, 13.35940),
            Coordinates(52.51283, 13.36030),
            Coordinates(52.51205, 13.36087),
            Coordinates(52.51120, 13.36120),
            Coordinates(52.51073, 13.35967),
            Coordinates(52.51033, 13.35828),
            Coordinates(52.51017, 13.35702),
            Coordinates(52.50986, 13.35590),
            Coordinates(52.50984, 13.35450),
            Coordinates(52.50990, 13.35300),
            Coordinates(52.50995, 13.35275)
        )
        val STORED_SESSION = StoredTrackingSession(
            state = TrackingState.Paused(
                TrackingMetrics(
                    elapsedMillis = 653_000L,
                    lastUpdateElapsedRealtimeMillis = 653_000L,
                    distanceMeters = 1_796.4,
                    path = RECORDED_PATH
                )
            ),
            activityType = ActivityType.Running,
            startedAtEpochMillis = 1_760_100_000_000L,
            plannedRoute = PLANNED_ROUTE
        )

        /** After the first Resume: 22 m on. */
        val FIXES_AHEAD = listOf(RECORDED_PATH.last(), Coordinates(52.51002, 13.35245))

        /** After the second: 45 m beside the route. */
        val FIXES_OFF_ROUTE =
            listOf(FIXES_AHEAD.last(), Coordinates(52.51025, 13.35225), Coordinates(52.51055, 13.35210))

        /** After the last: to 10 m before the route's end. */
        val FIXES_TO_THE_END =
            listOf(FIXES_AHEAD.last()) + PLANNED_ROUTE.subList(10, 13) + Coordinates(52.51242, 13.34708)
    }
}
