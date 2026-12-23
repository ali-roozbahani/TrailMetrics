package dev.roozbahani.trailmetrics.seam

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Build
import android.os.SystemClock
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.MainActivity
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.streak.StreakDeadline
import dev.roozbahani.trailmetrics.domain.usecase.RepeatRouteUseCase
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.LocalTimeZone
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assume.assumeTrue
import org.junit.FixMethodOrder
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TestRule
import org.junit.runner.RunWith
import org.junit.runners.MethodSorters
import org.junit.runners.model.Statement
import org.koin.core.context.GlobalContext
import org.koin.core.context.loadKoinModules
import org.koin.dsl.module
import java.io.IOException
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import kotlin.test.fail

/**
 * The screenshots of every state of design/route/spec.md on Android, light and dark, and the large-text edge case at
 * font scale 2: screenshot-only, run on demand (epic route-redesign S2, D5, D18). Without the instrumentation argument
 * `routeSpecScreenshots=true` every test skips itself, so the gate's run and the full run on main (which never pass
 * it) run none of it. On demand, from the repository root:
 *
 *     env 'ORG_GRADLE_PROJECT_android.testInstrumentationRunnerArguments.routeSpecScreenshots=true' \
 *       scripts/heavy-run.sh scripts/android-ui-tests.sh \
 *       --tests dev.roozbahani.trailmetrics.seam.RouteSpecScreenshotTest
 *
 * The pictures are taken with `screencap` into the run's additional test output folder (the instrumentation argument
 * `additionalTestOutputDir`), which Gradle copies to
 * `androidApp/app/build/outputs/connected_android_test_additional_output/` as `android-<theme>-<state>.png` and
 * `android-<theme>-large-<state>.png` (the state as the spec's id, `route.routed`; the permission banner as
 * `route.permission-off`, the streak pill as `route.empty-type-streak`, with `-ends-tomorrow` or `-ends-today`). The
 * four states of design/repeat-route/spec.md are taken too, by their own ids (`repeat.near`); the SDK's dot in them is
 * the emulator's location, not the fake's, so it can be out of the picture.
 *
 * The app runs on [FakeEdgesRule]'s graph. The directions fake answers with the loop through the request's own points
 * ([PinRouteDirections]), held until the test releases it, so route.generating can be taken and the routed line runs
 * along the pins; the routed shots are checked: the three numbered pins are found by their `waypoint` color and the
 * route line's `primary` must run along the segments from pin 1 to pin 2 and from pin 2 to pin 3. Every shot waits
 * until the picture has settled: three captures in a row with the same pixels (in route.generating the area above
 * the panel, whose spinner never settles). The theme is the system's night mode (the app follows System), the large
 * text the system font scale; both are set back after each test.
 *
 * The permission banner: the location fake reports the permission missing, so the screen asks; the permission is
 * marked user-fixed (never granted before in this run: the permission tests run first, by name), so the system answers
 * "denied" without a dialog of its own after the app's disclosure, and the screen shows the banner. The flag is cleared
 * after the test.
 */
@RunWith(AndroidJUnit4::class)
@FixMethodOrder(MethodSorters.NAME_ASCENDING)
class RouteSpecScreenshotTest {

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
    private val directions = PinRouteDirections()

    /** Whether this test changed the night mode or the font scale: only then is it set back (one change less). */
    private var changedNight = false
    private var changedFontScale = false

    @After
    fun systemBack() {
        if (changedNight) device.executeShellCommand("cmd uimode night no")
        if (changedFontScale) setFontScale(DEFAULT_FONT_SCALE)
        LOCATION_PERMISSIONS.forEach {
            device.executeShellCommand("pm clear-permission-flags $packageName $it user-fixed")
        }
    }

    // The permission tests first (names "a..."): no test before them has granted location.

    @Test
    fun aLightPermissionOff() = permissionOff(dark = false)

    @Test
    fun aDarkPermissionOff() = permissionOff(dark = true)

    @Test
    fun bLightPlanningStates() = planningStates(dark = false)

    @Test
    fun bDarkPlanningStates() = planningStates(dark = true)

    @Test
    fun cLightReadyNoType() = readyNoType(dark = false)

    @Test
    fun cDarkReadyNoType() = readyNoType(dark = true)

    @Test
    fun dLightErrorOffline() = errorOffline(dark = false, large = false)

    @Test
    fun dDarkErrorOffline() = errorOffline(dark = true, large = false)

    @Test
    fun eLightProfileSettings() = profileSettings(dark = false)

    @Test
    fun eDarkProfileSettings() = profileSettings(dark = true)

    @Test
    fun fLightLargeReadyAndRouted() = readyAndRouted(dark = false)

    @Test
    fun fDarkLargeReadyAndRouted() = readyAndRouted(dark = true)

    @Test
    fun gLightLargeErrorOffline() = errorOffline(dark = false, large = true)

    @Test
    fun gDarkLargeErrorOffline() = errorOffline(dark = true, large = true)

    @Test
    fun hLightStreakNotNear() = streak(dark = false, StreakDeadline.NotNear)

    @Test
    fun hDarkStreakNotNear() = streak(dark = true, StreakDeadline.NotNear)

    @Test
    fun hLightStreakEndsTomorrow() = streak(dark = false, StreakDeadline.EndsTomorrow)

    @Test
    fun hDarkStreakEndsTomorrow() = streak(dark = true, StreakDeadline.EndsTomorrow)

    @Test
    fun hLightStreakEndsToday() = streak(dark = false, StreakDeadline.EndsToday)

    @Test
    fun hDarkStreakEndsToday() = streak(dark = true, StreakDeadline.EndsToday)

    @Test
    fun iLightLargeStreakEndsTomorrow() = streak(dark = false, StreakDeadline.EndsTomorrow, large = true)

    @Test
    fun iDarkLargeStreakEndsTomorrow() = streak(dark = true, StreakDeadline.EndsTomorrow, large = true)

    @Test
    fun jLightRepeatStates() = repeatStates(dark = false)

    @Test
    fun jDarkRepeatStates() = repeatStates(dark = true)

    /**
     * The four states of design/repeat-route/spec.md: repeat.locating, repeat.too-far, repeat.near and, with Walking
     * chosen for the line of a run, repeat.type-changed. Asked for as Detail does, but before the app is launched: the
     * accessibility tree missed the panel when the route replaced the plan of a screen that was already up ([routed]).
     */
    private fun repeatStates(dark: Boolean) {
        val run = activityDaysAgo(1).copy(plannedRoutePoints = REPEATED_LOOP)
        val isRequested = runBlocking { GlobalContext.get().get<RepeatRouteUseCase>()(run) }
        assertTrue(isRequested, "the activity's route cannot be repeated")
        onRouteScreen(dark, large = false) { repeatShots(dark) }
    }

    private fun repeatShots(dark: Boolean) {
        waitFor(By.text(LOCATING), "no repeat.locating panel")
        shot(dark, "repeat.locating")
        fixUntil(TOO_FAR_LOCATION, "no repeat.too-far warning") { device.hasObject(By.text(TOO_FAR)) }
        shot(dark, "repeat.too-far")
        fixUntil(REPEATED_LOOP.first(), "the warning stays near the line") {
            !device.hasObject(By.text(TOO_FAR)) && !device.hasObject(By.text(LOCATING))
        }
        shot(dark, "repeat.near")
        waitFor(By.text("Walking"), "no activity type Walking").click()
        waitFor(By.text("Estimated time · walking"), "no repeat.type-changed estimate")
        shot(dark, "repeat.type-changed")
    }

    /**
     * Sends the fix until [isShown]: one sent before the screen listens is lost. Each look reads the accessibility tree
     * anew: UiAutomation's cache has kept a panel that the screen no longer showed.
     */
    private fun fixUntil(location: Coordinates, message: String, isShown: () -> Boolean) {
        val deadline = System.currentTimeMillis() + WAIT_MS
        while (!isShown()) {
            if (System.currentTimeMillis() > deadline) failWithPicture(message)
            fakeEdges.edges.location.send(
                LocationUpdate.Success(location, speedMetersPerSecond = null, accuracyMeters = 5f)
            )
            device.waitForIdle()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) instrumentation.uiAutomation.clearCache()
        }
    }

    /**
     * The streak pill ("Streak") on route.empty-type: five active days, the last one as many days before the fixed
     * clock's today as [deadline] says.
     */
    private fun streak(dark: Boolean, deadline: StreakDeadline, large: Boolean = false) {
        val (daysSinceLast, warning, state) = when (deadline) {
            StreakDeadline.NotNear -> Triple(0, null, "route.empty-type-streak")
            StreakDeadline.EndsTomorrow -> Triple(5, "Ends tomorrow", "route.empty-type-streak-ends-tomorrow")
            StreakDeadline.EndsToday -> Triple(6, "Ends today", "route.empty-type-streak-ends-today")
        }
        // Before the Activity starts, so the use case is built on the fixed clock and zone.
        loadKoinModules(
            module {
                single<Clock> { FixedClock }
                single<LocalTimeZone> { Utc }
            }
        )
        runBlocking {
            repeat(STREAK_DAYS) { day ->
                fakeEdges.edges.activityHistory.saveActivity(activityDaysAgo(daysSinceLast + day))
            }
        }
        onRouteScreen(dark, large) {
            chooseRunning()
            waitFor(By.text("$STREAK_DAYS active days"), "no streak pill")
            if (warning != null) waitFor(By.text(warning), "no warning \"$warning\" in the streak pill")
            shot(dark, state, large = large)
        }
    }

    private fun activityDaysAgo(days: Int): ActivityRecord {
        val startedAt = FixedClock.nowMillis() - days * DAY_MILLIS
        return ActivityRecord(
            id = 0L,
            activityType = ActivityType.Running,
            startedAtEpochMillis = startedAt,
            endedAtEpochMillis = startedAt + ACTIVITY_MILLIS,
            distanceMeters = ROUTE_DISTANCE_METERS,
            durationMillis = ACTIVITY_MILLIS,
            averageSpeedMetersPerSecond = null,
            calories = null,
            plannedRoutePoints = emptyList(),
            actualPath = emptyList(),
            snapshotFilePath = null
        )
    }

    /** route.empty-no-type, route.empty-type, route.placing (2 of 3 points), route.ready, route.generating, routed. */
    private fun planningStates(dark: Boolean) = onRouteScreen(dark, large = false) {
        shot(dark, "route.empty-no-type")
        chooseRunning()
        waitFor(By.text("Tap the map to plan a route, or start right away."), "no route.empty-type hint")
        shot(dark, "route.empty-type")
        placePoints(2)
        shot(dark, "route.placing")
        placePoints(1, alreadyPlaced = 2)
        shot(dark, "route.ready")
        waitFor(By.text("Generate route"), "no Generate route button").click()
        waitFor(By.text("Generating your running route…"), "no route.generating panel")
        shot(dark, "route.generating", settleAbovePanelOnly = true)
        routed(dark, large = false)
    }

    /** route.ready-no-type: three points and no type. */
    private fun readyNoType(dark: Boolean) = onRouteScreen(dark, large = false) {
        placePoints(3)
        waitFor(By.text("Choose an activity type first."), "no route.ready-no-type hint")
        shot(dark, "route.ready-no-type")
    }

    /** route.error-offline: the directions call fails with no connection. */
    private fun errorOffline(dark: Boolean, large: Boolean) {
        directions.failsWithNoConnection = true
        directions.release()
        onRouteScreen(dark, large) {
            chooseRunning()
            placePoints(3)
            waitFor(By.text("Generate route"), "no Generate route button").click()
            waitFor(By.text("No connection. Your points are kept."), "no route.error-offline banner")
            shot(dark, "route.error-offline", large = large)
        }
    }

    /** The large-text route.ready and route.routed. */
    private fun readyAndRouted(dark: Boolean) = onRouteScreen(dark, large = true) {
        chooseRunning()
        placePoints(3)
        shot(dark, "route.ready", large = true)
        waitFor(By.text("Generate route"), "no Generate route button").click()
        waitFor(By.text("Generating your running route…"), "no route.generating panel")
        routed(dark, large = true)
    }

    /** route.profile-settings: the profile and settings sheet over the Route screen. */
    private fun profileSettings(dark: Boolean) = onRouteScreen(dark, large = false) {
        waitFor(By.desc("User Profile"), "no profile button").click()
        waitFor(By.text("Profile and settings"), "no profile and settings sheet")
        shot(dark, "route.profile-settings")
    }

    /** The permission banner ("Edge cases", location permission off), after the app's disclosure. */
    private fun permissionOff(dark: Boolean) {
        val granted = LOCATION_PERMISSIONS.filter {
            instrumentation.targetContext.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
        }
        assertTrue(granted.isEmpty(), "location is already granted ($granted): run the class on a fresh emulator")
        LOCATION_PERMISSIONS.forEach {
            device.executeShellCommand("pm set-permission-flags $packageName $it user-fixed")
        }
        loadKoinModules(module { single<LocationRepository> { PermissionOffLocation() } })
        night(dark)
        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor(By.text("Continue"), "no location disclosure").click()
            waitFor(By.text("Location permission is off."), "no permission banner")
            shot(dark, "route.permission-off")
        }
    }

    /** Grants location, sets the theme and the text size, and runs [steps] on the Route screen. */
    private fun onRouteScreen(dark: Boolean, large: Boolean, steps: () -> Unit) {
        LOCATION_PERMISSIONS.forEach { instrumentation.uiAutomation.grantRuntimePermission(packageName, it) }
        loadKoinModules(module { single<DirectionsRepository> { directions } })
        night(dark)
        if (large) {
            changedFontScale = true
            setFontScale(LARGE_FONT_SCALE)
        }
        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor(By.text("Activity type"), "the Route screen is not shown")
            steps()
        }
    }

    /**
     * Releases the held directions call and waits for route.routed: its Start in the accessibility tree, or the route
     * line along the pins in the picture (the tree has missed the routed panel in some runs while the screen showed
     * it). Then takes the shot and, at the default text size, checks the line in it.
     */
    private fun routed(dark: Boolean, large: Boolean) {
        directions.release()
        val name = name(dark, "route.routed", large)
        val deadline = System.currentTimeMillis() + WAIT_MS
        var problem: String? = "not looked at yet"
        while (problem != null && !device.hasObject(By.pkg(packageName).text("Start"))) {
            if (System.currentTimeMillis() > deadline) fail("no route.routed panel after the release: $problem")
            problem = routeLineProblem(capture(), dark, name)
        }
        val pixels = shot(dark, "route.routed", large = large)
        // At font scale 2 the pins can sit under the panel: only the default text size is checked.
        if (!large) routeLineProblem(pixels, dark, name)?.let { fail(it) }
    }

    private fun setFontScale(scale: Float) {
        device.executeShellCommand("settings put system font_scale $scale")
        // The setting reaches the process as a configuration change: wait for it (bounded) before the next Activity.
        val deadline = System.currentTimeMillis() + WAIT_MS
        while (instrumentation.targetContext.resources.configuration.fontScale != scale) {
            if (System.currentTimeMillis() > deadline) fail("the font scale $scale did not reach the app")
            device.waitForIdle()
        }
    }

    /**
     * Null when the three numbered pins are in the picture above the panel and the route line's color runs along the
     * segments from pin 1 to pin 2 and from pin 2 to pin 3; otherwise what is missing. The pins were placed at x 0.25
     * (1), 0.75 (2) and 0.5 (3) of the screen ([placePoints]), so their order from left to right is 1, 3, 2.
     */
    private fun routeLineProblem(pixels: ScreenPixels, dark: Boolean, shotName: String): String? {
        val pins = pixels.waypointPins(panelTop()).sortedBy { it.minX }
        if (pins.size != REQUIRED_POINTS) return "$shotName: numbered pins found above the panel: $pins"
        val route = TokenColor.primary(dark)
        return listOf(Triple("pin 1 to pin 2", pins[0], pins[2]), Triple("pin 2 to pin 3", pins[2], pins[1]))
            .firstNotNullOfOrNull { (segment, first, second) ->
                val coverage = pixels.coverage(route, first.tip, second.tip)
                if (coverage >= MIN_LINE_COVERAGE) {
                    null
                } else {
                    "$shotName: the route line ($route) is missing along $segment ($first to $second): " +
                        "${(coverage * PERCENT).toInt()} % of the samples have it"
                }
            }
    }

    private fun chooseRunning() {
        waitFor(By.text("Running"), "no activity type Running").click()
    }

    /**
     * Taps [count] points on the map, above the panel: x 0.25, 0.75 and 0.5 of the screen, the first two at 0.3 of the
     * height above the panel and the third at 0.7, each tap once the previous one is on the panel's counter.
     */
    private fun placePoints(count: Int, alreadyPlaced: Int = 0) {
        repeat(count) { index ->
            val point = alreadyPlaced + index
            val (fractionX, fractionY) = TAP_POINTS[point]
            device.click((device.displayWidth * fractionX).toInt(), (panelTop() * fractionY).toInt())
            // From the third point on, Generate route is shown (with or without a type, D10).
            val placed =
                if (point + 1 < REQUIRED_POINTS) "${point + 1} of $REQUIRED_POINTS points" else "Generate route"
            waitFor(By.text(placed), "point ${point + 1} not added")
        }
    }

    /** The panel's top edge in pixels: the "Activity type" label, the panel's first line, less its 16 dp padding. */
    private fun panelTop(): Int {
        val label = waitFor(By.text("Activity type"), "no panel")
        return label.visibleBounds.top - (PANEL_PADDING_DP * density).toInt()
    }

    /** Waits until the picture has settled, writes it with `screencap` and returns its pixels. */
    private fun shot(
        dark: Boolean,
        state: String,
        large: Boolean = false,
        settleAbovePanelOnly: Boolean = false
    ): ScreenPixels {
        val area = Rect(0, 0, device.displayWidth, if (settleAbovePanelOnly) panelTop() else device.displayHeight)
        val name = name(dark, state, large)
        val pixels = settledPixels(area, name)
        val folder = InstrumentationRegistry.getArguments().getString(OUTPUT_ARGUMENT)
        assertNotNull(folder, "no $OUTPUT_ARGUMENT argument: Gradle copies nothing back")
        device.executeShellCommand("mkdir -p $folder")
        device.executeShellCommand("screencap -p $folder/$name.png")
        return pixels
    }

    /** Three captures in a row with the same pixels in [area], within 15 s. */
    private fun settledPixels(area: Rect, name: String): ScreenPixels {
        val deadline = System.currentTimeMillis() + SETTLE_MS
        var last = capture()
        var sameInARow = 0
        while (sameInARow < 2) {
            if (System.currentTimeMillis() > deadline) fail("$name: the picture did not settle in $SETTLE_MS ms")
            val next = capture()
            sameInARow = if (next.isSame(last, area)) sameInARow + 1 else 0
            last = next
        }
        return last
    }

    private fun capture(): ScreenPixels {
        val bitmap: Bitmap = checkNotNull(instrumentation.uiAutomation.takeScreenshot()) { "no screenshot" }
        return ScreenPixels(bitmap, density)
    }

    private fun night(dark: Boolean) {
        if (dark) {
            device.executeShellCommand("cmd uimode night yes")
            changedNight = true
        }
    }

    /** Waits for [selector]; if it never comes, keeps the screen as `failed-<message>.png` and fails with [message]. */
    private fun waitFor(selector: BySelector, message: String): UiObject2 =
        device.wait(Until.findObject(selector), WAIT_MS) ?: failWithPicture(message)

    private fun failWithPicture(message: String): Nothing {
        val folder = InstrumentationRegistry.getArguments().getString(OUTPUT_ARGUMENT)
        val file = "failed-" + message.replace(Regex("[^A-Za-z0-9.-]"), "_")
        if (folder != null) device.executeShellCommand("screencap -p $folder/$file.png")
        fail(message)
    }

    /** `android-<theme>-<state>`, or `android-<theme>-large-<state>`; the state is the spec's id ("route.routed"). */
    private fun name(dark: Boolean, state: String, large: Boolean) =
        "android-${if (dark) "dark" else "light"}-${if (large) "large-" else ""}$state"

    /**
     * The directions fake of this class: each call waits until [release], then fails with no connection when
     * [failsWithNoConnection], or returns the closed loop through the request's own points (the start, the waypoints in
     * order, the start), 4.2 km long, so the panel shows the spec's "4.2 km" and "≈ 25 min" and the solid line runs
     * along the pins (D18).
     */
    private class PinRouteDirections : DirectionsRepository {
        private val gate = CompletableDeferred<Unit>()
        var failsWithNoConnection = false

        fun release() {
            gate.complete(Unit)
        }

        override suspend fun getClosedRoute(
            startPoint: Coordinates,
            waypoints: List<Coordinates>,
            travelMode: TravelMode
        ): Result<Route> {
            gate.await()
            if (failsWithNoConnection) return Result.failure(RouteError.NoConnection(IOException("UI test: offline")))
            val points = (listOf(startPoint) + waypoints + startPoint).mapIndexed { index, coordinates ->
                RoutePoint(coordinates, index)
            }
            return Result.success(Route(points = points, distanceMeters = ROUTE_DISTANCE_METERS))
        }
    }

    /** The location while the permission is off: every read fails as the real repository's does then. */
    private class PermissionOffLocation : LocationRepository {
        override suspend fun getCurrentLocation(): Result<Coordinates> =
            Result.failure(RouteError.MissingLocationPermission())

        override fun observeLocationUpdates(): Flow<LocationUpdate> = emptyFlow()
    }

    /** Noon of one day, whenever the class runs. */
    private object FixedClock : Clock {
        override fun nowMillis(): Long = 20_454 * DAY_MILLIS + DAY_MILLIS / 2
        override fun elapsedRealtimeMillis(): Long = SystemClock.elapsedRealtime()
    }

    private object Utc : LocalTimeZone {
        override fun utcOffsetMillisAt(epochMillis: Long): Long = 0L
    }

    private companion object {
        const val ON_DEMAND_ARGUMENT = "routeSpecScreenshots"
        const val OUTPUT_ARGUMENT = "additionalTestOutputDir"
        const val WAIT_MS = 15_000L
        const val SETTLE_MS = 15_000L
        const val LARGE_FONT_SCALE = 2.0f
        const val DEFAULT_FONT_SCALE = 1.0f
        const val PANEL_PADDING_DP = 16
        const val REQUIRED_POINTS = 3
        const val MIN_LINE_COVERAGE = 0.9
        const val PERCENT = 100
        const val ROUTE_DISTANCE_METERS = 4_200.0
        const val STREAK_DAYS = 5
        const val DAY_MILLIS = 86_400_000L
        const val ACTIVITY_MILLIS = 1_500_000L
        val LOCATION_PERMISSIONS = listOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION
        )
        const val LOCATING = "Finding your location…"
        const val TOO_FAR = "You're too far from this route. Move closer to start."

        /** About 4.2 km around, from the fake's current location. */
        val REPEATED_LOOP = listOf(
            Coordinates(47.0, 8.0),
            Coordinates(47.009, 8.0),
            Coordinates(47.009, 8.0145),
            Coordinates(47.0, 8.0145),
            Coordinates(47.0, 8.0)
        )
        val TOO_FAR_LOCATION = Coordinates(47.1, 8.0)
        val TAP_POINTS = listOf(0.25f to 0.3f, 0.75f to 0.3f, 0.5f to 0.7f)
    }
}
