package dev.roozbahani.trailmetrics.seam

import android.Manifest
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.Direction
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.MainActivity
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TestRule
import org.junit.runner.RunWith
import org.junit.runners.model.Statement
import java.io.File
import java.time.LocalDateTime
import java.time.ZoneId
import kotlin.math.cos
import kotlin.math.sin
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import kotlin.test.fail

/**
 * The screenshots of every state of design/history/spec.md on Android, light and dark, and the list and Detail at font
 * scale 2: screenshot-only, run on demand, as [RouteSpecScreenshotTest] is. Without the instrumentation argument
 * `historySpecScreenshots=true` the class skips itself. On demand, from the repository root:
 *
 *     env 'ORG_GRADLE_PROJECT_android.testInstrumentationRunnerArguments.historySpecScreenshots=true' \
 *       scripts/heavy-run.sh scripts/android-ui-tests.sh \
 *       --tests dev.roozbahani.trailmetrics.seam.HistorySpecScreenshotTest
 *
 * The pictures are `android-<theme>-<state>.png` and `android-<theme>-large-<state>.png` (the state as the spec's id)
 * in the run's additional test output, which Gradle copies to
 * `androidApp/app/build/outputs/connected_android_test_additional_output/`.
 *
 * The app runs on [FakeEdgesRule]'s graph with the four activities of design/history/index.html, in two months, the
 * last one without an image. The images are drawn by this class in the shape of a portrait phone's map, the route in
 * their middle, as Tracking stores them. The app's locale is en-IE, as the mockup's texts are.
 */
@RunWith(AndroidJUnit4::class)
class HistorySpecScreenshotTest {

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

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val device: UiDevice = UiDevice.getInstance(instrumentation)
    private val packageName: String = instrumentation.targetContext.packageName
    private val density: Float = instrumentation.targetContext.resources.displayMetrics.density
    private val images: List<File> =
        (1..IMAGE_COUNT).map { File(instrumentation.targetContext.cacheDir, "history-spec-$it.png") }

    @get:Rule(order = 1)
    val fakeEdges = FakeEdgesRule(seededActivities = seededActivities())

    private var changedNight = false
    private var changedFontScale = false

    @Before
    fun setUp() {
        LOCATION_PERMISSIONS.forEach { instrumentation.uiAutomation.grantRuntimePermission(packageName, it) }
        images.forEachIndexed { index, file -> drawMapImage(file, turn = index) }
        device.executeShellCommand("cmd locale set-app-locales $packageName --locales $MOCKUP_LOCALE")
        eventually("the app's locale did not become $MOCKUP_LOCALE") {
            instrumentation.targetContext.resources.configuration.locales[0].toLanguageTag() == MOCKUP_LOCALE
        }
    }

    @After
    fun systemBack() {
        images.forEach { it.delete() }
        device.executeShellCommand("cmd locale set-app-locales $packageName --locales")
        if (changedNight) device.executeShellCommand("cmd uimode night no")
        if (changedFontScale) setFontScale(DEFAULT_FONT_SCALE)
    }

    @Test
    fun lightListAndSwipe() = listAndSwipe(dark = false)

    @Test
    fun darkListAndSwipe() = listAndSwipe(dark = true)

    @Test
    fun lightEmpty() = empty(dark = false)

    @Test
    fun darkEmpty() = empty(dark = true)

    @Test
    fun lightDetail() = detail(dark = false)

    @Test
    fun darkDetail() = detail(dark = true)

    @Test
    fun lightDetailNoPlan() = detailNoPlan(dark = false)

    @Test
    fun darkDetailNoPlan() = detailNoPlan(dark = true)

    @Test
    fun lightLarge() = large(dark = false)

    @Test
    fun darkLarge() = large(dark = true)

    /** history.list (its top and, as `history.list-end`, its end), history.swipe and history.delete-confirm. */
    private fun listAndSwipe(dark: Boolean) = onHistory(dark) {
        shot(dark, "history.list")
        scrollToEnd()
        shot(dark, "history.list-end")
        waitFor(By.scrollable(true), "no list").fling(Direction.UP)
        val card = card(PLANNED_DISTANCE).visibleBounds
        val drag = (SWIPE_DP * density).toInt()
        device.swipe(card.centerX(), card.centerY(), card.centerX() - drag, card.centerY(), SWIPE_STEPS)
        val action = waitFor(By.text("Delete"), "no Delete action after the swipe")
        shot(dark, "history.swipe")
        action.click()
        waitFor(By.text("Delete this activity?"), "no confirmation")
        shot(dark, "history.delete-confirm")
    }

    private fun empty(dark: Boolean) {
        runBlocking { seededActivities().forEach { fakeEdges.edges.activityHistory.deleteActivity(it.id) } }
        onHistory(dark) {
            waitFor(By.text("Go to Route"), "no empty state")
            shot(dark, "history.empty")
        }
    }

    /** history.detail and history.detail-delete-confirm. */
    private fun detail(dark: Boolean) = onHistory(dark) {
        openDetail(PLANNED_DISTANCE)
        shot(dark, "history.detail", showsMap = true)
        assertPathIsInFreeArea(dark, type = "Running")
        waitFor(By.desc("Delete activity"), "no Delete button").click()
        waitFor(By.text("Delete this activity?"), "no confirmation")
        shot(dark, "history.detail-delete-confirm")
    }

    private fun detailNoPlan(dark: Boolean) = onHistory(dark) {
        openDetail(UNPLANNED_DISTANCE)
        shot(dark, "history.detail-no-plan", showsMap = true)
        assertPathIsInFreeArea(dark, type = "Cycling")
    }

    /** The list, Detail and the end of Detail's panel at font scale 2. */
    private fun large(dark: Boolean) {
        changedFontScale = true
        setFontScale(LARGE_FONT_SCALE)
        onHistory(dark) {
            shot(dark, "history.list", large = true)
            openDetail(PLANNED_DISTANCE)
            shot(dark, "history.detail", large = true, showsMap = true)
            assertPathIsInFreeArea(dark, type = "Running")
            scrollPanelToEnd()
            shot(dark, "history.detail-end", large = true, showsMap = true)
        }
    }

    private fun onHistory(dark: Boolean, steps: () -> Unit) {
        if (dark) {
            device.executeShellCommand("cmd uimode night yes")
            changedNight = true
            eventually("the dark theme did not reach the app") {
                val uiMode = instrumentation.targetContext.resources.configuration.uiMode
                uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
            }
        }
        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor(By.text("History"), "the tabs are not shown").click()
            waitFor(By.text("Route"), "History is not shown")
            steps()
        }
    }

    private fun card(distance: String): UiObject2 = waitFor(By.textContains(distance), "no card with $distance")

    private fun openDetail(distance: String) {
        card(distance).click()
        waitFor(By.desc("Delete activity"), "Detail is not shown")
    }

    /**
     * The recorded path is between the corner buttons and the panel (design/history/spec.md, "Detail panel"): its color
     * is in the free area, and neither beside the buttons nor in the strip above the panel's [type] chip.
     */
    private fun assertPathIsInFreeArea(dark: Boolean, type: String) {
        val buttons = waitFor(By.desc("Delete activity"), "no Delete button").visibleBounds
        val chip = waitFor(By.text(type), "no $type chip").visibleBounds
        val stripTop = chip.top - (STRIP_ABOVE_CHIP_DP * density).toInt()
        val pixels = capture()
        val primary = TokenColor.primary(dark)
        val width = device.displayWidth
        assertTrue(pixels.share(primary, Rect(0, buttons.bottom, width, stripTop)) > 0, "the path is not on the map")
        assertEquals(0.0, pixels.share(primary, Rect(0, stripTop, width, chip.top)), "the path runs under the panel")
        val besideButtons = Rect(0, buttons.top, width, buttons.bottom)
        assertEquals(0.0, pixels.share(primary, besideButtons), "the path runs beside the buttons")
    }

    /** Scrolls the list until it says that it cannot scroll further. */
    private fun scrollToEnd() = eventually("the content did not scroll to its end") {
        device.waitForIdle()
        shownScrollable()?.let(::isAtEnd) == true
    }

    /** As [scrollToEnd], for Detail's panel: one that fits is not scrollable, and its end is already shown. */
    private fun scrollPanelToEnd() = eventually("the panel did not scroll to its end") {
        device.waitForIdle()
        shownScrollable()?.let(::isAtEnd) ?: device.hasObject(By.text("Repeat route"))
    }

    private fun shownScrollable(): AccessibilityNodeInfo? =
        instrumentation.uiAutomation.rootInActiveWindow?.let(::findScrollable)

    private fun isAtEnd(scrollable: AccessibilityNodeInfo): Boolean =
        !scrollable.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)

    private fun findScrollable(node: AccessibilityNodeInfo): AccessibilityNodeInfo? {
        if (node.isScrollable) return node
        return (0 until node.childCount).firstNotNullOfOrNull { index -> node.getChild(index)?.let(::findScrollable) }
    }

    private fun setFontScale(scale: Float) {
        device.executeShellCommand("settings put system font_scale $scale")
        eventually("the font scale $scale did not reach the app") {
            instrumentation.targetContext.resources.configuration.fontScale == scale
        }
    }

    /** Waits until the picture has settled, with [showsMap] also until the map is drawn; writes it with `screencap`. */
    private fun shot(dark: Boolean, state: String, large: Boolean = false, showsMap: Boolean = false) {
        val name = "android-${if (dark) "dark" else "light"}-${if (large) "large-" else ""}$state"
        awaitSettledPicture(name) { !showsMap || isMapDrawn(it, dark) }
        val folder = InstrumentationRegistry.getArguments().getString(OUTPUT_ARGUMENT)
        assertNotNull(folder, "no $OUTPUT_ARGUMENT argument: Gradle copies nothing back")
        device.executeShellCommand("mkdir -p $folder")
        device.executeShellCommand("screencap -p $folder/$name.png")
    }

    /** Three captures in a row with the same pixels, the last one [ready]. */
    private fun awaitSettledPicture(name: String, ready: (ScreenPixels) -> Boolean) {
        val screen = Rect(0, 0, device.displayWidth, device.displayHeight)
        var last = capture()
        var sameInARow = 0
        eventually("$name: the picture did not settle, or its map was not drawn") {
            val next = capture()
            sameInARow = if (next.isSame(last, screen)) sameInARow + 1 else 0
            last = next
            sameInARow >= 2 && ready(next)
        }
    }

    /**
     * Whether the path is on the map and no ground without tiles is left. Before the map draws anything there is no
     * such ground either, so the path is asked for too. The SDK's first, coarse tiles count as drawn.
     */
    private fun isMapDrawn(pixels: ScreenPixels, dark: Boolean): Boolean {
        val buttons = waitFor(By.desc("Delete activity"), "no Delete button").visibleBounds
        val mapPart = Rect(0, buttons.bottom, pixels.width, (pixels.height * MAP_PART).toInt())
        return pixels.share(TokenColor.primary(dark), mapPart) > 0 &&
            pixels.share(MAP_WITHOUT_TILES, Rect(0, 0, pixels.width, pixels.height)) < TILES_MISSING_SHARE
    }

    private fun capture(): ScreenPixels =
        ScreenPixels(checkNotNull(instrumentation.uiAutomation.takeScreenshot()) { "no screenshot" }, density)

    private fun waitFor(selector: BySelector, message: String): UiObject2 =
        device.wait(Until.findObject(selector), WAIT_MS) ?: fail(message)

    private fun eventually(message: String, condition: () -> Boolean) {
        val deadline = System.currentTimeMillis() + WAIT_MS
        while (!condition()) {
            if (System.currentTimeMillis() > deadline) fail(message)
            device.waitForIdle()
        }
    }

    /** The activities of design/history/index.html, newest first; the third is the walk with no known calories. */
    private fun seededActivities(): List<ActivityRecord> = listOf(
        activity(1L, ActivityType.Running, LocalDateTime.of(2026, 12, 20, 9, 14), 5_230.0, 1_868_000L).copy(
            averageSpeedMetersPerSecond = 2.8f,
            calories = 412.0,
            plannedRoutePoints = loop(PLANNED_WOBBLE),
            snapshotFilePath = images[0].absolutePath
        ),
        activity(2L, ActivityType.Cycling, LocalDateTime.of(2026, 12, 12, 14, 2), 21_400.0, 3_891_000L)
            .copy(calories = 655.0, snapshotFilePath = images[1].absolutePath),
        activity(3L, ActivityType.Walking, LocalDateTime.of(2026, 11, 27, 18, 40), 2_810.0, 2_302_000L)
            .copy(snapshotFilePath = images[2].absolutePath),
        activity(4L, ActivityType.Running, LocalDateTime.of(2026, 11, 15, 8, 55), 7_020.0, 2_650_000L)
            .copy(calories = 540.0)
    )

    private fun activity(
        id: Long,
        type: ActivityType,
        start: LocalDateTime,
        meters: Double,
        millis: Long
    ): ActivityRecord {
        val startedAt = start.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        return ActivityRecord(
            id = id,
            activityType = type,
            startedAtEpochMillis = startedAt,
            endedAtEpochMillis = startedAt + millis,
            distanceMeters = meters,
            durationMillis = millis,
            averageSpeedMetersPerSecond = (meters * MILLIS_PER_SECOND / millis).toFloat(),
            calories = null,
            plannedRoutePoints = emptyList(),
            actualPath = loop(RECORDED_WOBBLE),
            snapshotFilePath = null
        )
    }

    /** A closed loop of about 5 km; another [wobble] gives a loop that runs beside it. */
    private fun loop(wobble: Double): List<Coordinates> = (0..LOOP_POINTS).map { index ->
        val angle = 2 * Math.PI * index / LOOP_POINTS
        val radius = 1 + wobble * sin(3 * angle)
        Coordinates(
            latitude = CENTER.latitude + LOOP_LATITUDE * radius * cos(angle),
            longitude = CENTER.longitude + LOOP_LONGITUDE * radius * sin(angle)
        )
    }

    /** A stand-in for a stored map image: flat map colors, streets, and a route around the centre, turned by [turn]. */
    private fun drawMapImage(file: File, turn: Int) {
        val bitmap = Bitmap.createBitmap(IMAGE_WIDTH, IMAGE_HEIGHT, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.drawColor(MAP_GROUND)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
        paint.color = MAP_STREET
        paint.strokeWidth = STREET_WIDTH
        for (y in 0..IMAGE_HEIGHT step STREET_STEP) {
            canvas.drawLine(0f, y.toFloat(), IMAGE_WIDTH.toFloat(), y - STREET_SLOPE, paint)
        }
        for (x in 0..IMAGE_WIDTH step STREET_STEP) {
            canvas.drawLine(x.toFloat(), 0f, x + STREET_SLOPE, IMAGE_HEIGHT.toFloat(), paint)
        }
        paint.color = TokenColor.primary(dark = false).argb
        paint.strokeWidth = ROUTE_WIDTH
        val route = Path()
        (0..LOOP_POINTS).forEach { index ->
            val angle = 2 * Math.PI * index / LOOP_POINTS
            val radius = 1 + RECORDED_WOBBLE * sin(3 * angle + turn)
            val x = (IMAGE_WIDTH / 2 + ROUTE_RADIUS_X * radius * cos(angle)).toFloat()
            val y = (IMAGE_HEIGHT / 2 + ROUTE_RADIUS_Y * radius * sin(angle)).toFloat()
            if (index == 0) route.moveTo(x, y) else route.lineTo(x, y)
        }
        canvas.drawPath(route, paint)
        file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, PNG_QUALITY, it) }
        bitmap.recycle()
    }

    private companion object {
        const val ON_DEMAND_ARGUMENT = "historySpecScreenshots"
        const val OUTPUT_ARGUMENT = "additionalTestOutputDir"
        const val MOCKUP_LOCALE = "en-IE"
        const val WAIT_MS = 20_000L
        const val LARGE_FONT_SCALE = 2.0f
        const val DEFAULT_FONT_SCALE = 1.0f
        const val PLANNED_DISTANCE = "5.23 km"
        const val UNPLANNED_DISTANCE = "21.40 km"

        /** Past half of the 96 dp action, and less than the action: the swipe rests open. */
        const val SWIPE_DP = 85
        const val SWIPE_STEPS = 60

        /** The panel's padding and the chip's, and a part of the gap that the camera fit leaves above the panel. */
        const val STRIP_ABOVE_CHIP_DP = 48

        /** The ground the Maps SDK shows where it has no tile yet; no color of the app or of a drawn map. */
        val MAP_WITHOUT_TILES = TokenColor(0xFFDED7D6.toInt())
        const val TILES_MISSING_SHARE = 0.01

        /** The part of the screen's height that no panel covers: a panel takes at most half of it. */
        const val MAP_PART = 0.45
        const val MILLIS_PER_SECOND = 1_000
        val CENTER = Coordinates(47.0502, 8.3093)
        const val LOOP_POINTS = 60
        const val LOOP_LATITUDE = 0.006
        const val LOOP_LONGITUDE = 0.007
        const val RECORDED_WOBBLE = 0.2
        const val PLANNED_WOBBLE = 0.08
        const val IMAGE_COUNT = 3
        const val IMAGE_WIDTH = 1080
        const val IMAGE_HEIGHT = 2200
        const val STREET_STEP = 260
        const val STREET_WIDTH = 24f
        const val STREET_SLOPE = 90f
        const val ROUTE_WIDTH = 14f
        const val ROUTE_RADIUS_X = 330
        const val ROUTE_RADIUS_Y = 130
        const val PNG_QUALITY = 100
        const val MAP_GROUND = 0xFFE9EBE3.toInt()
        const val MAP_STREET = 0xFFFFFFFF.toInt()
        val LOCATION_PERMISSIONS = listOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION
        )
    }
}
