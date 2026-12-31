package dev.roozbahani.trailmetrics.feature.tracking

import android.graphics.Rect
import androidx.activity.ComponentActivity
import androidx.annotation.StringRes
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import androidx.core.graphics.Insets
import androidx.core.view.DisplayCutoutCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.core.ui.R as CoreUiR
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.StopRequest
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** Where `design/tracking/spec.md`, "Layout" (Landscape) and "Edge cases", puts what covers the map. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // Text has its real width only with it.
@Config(sdk = [35], qualifiers = TrackingScreenLandscapeTest.PHONE, shadows = [ShadowMapView::class])
class TrackingScreenLandscapeTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()
    private lateinit var camera: MovingCamera
    private val snackBarHostState = SnackbarHostState()
    private lateinit var scope: CoroutineScope
    private var shown by mutableStateOf(TrackingScreenState())

    @Before
    fun setUp() {
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = fakeMap
        camera = MovingCamera(fakeMap)
    }

    @After
    fun tearDown() {
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
    }

    private fun show(state: TrackingScreenState, fontScale: Float = 1f) {
        shown = state
        composeRule.setContent {
            scope = rememberCoroutineScope()
            CompositionLocalProvider(
                LocalDensity provides Density(LocalDensity.current.density, fontScale),
                LocalInspectionMode provides false
            ) {
                TrailMetricsTheme(darkTheme = false) {
                    TrackingScreen(
                        state = shown,
                        liveValues = TrackingLiveValues(elapsedMillis = { 0L }, compassHeading = { null }),
                        onAction = {},
                        initialStartPoint = START,
                        snackBarHostState = snackBarHostState,
                        platformActions = TrackingPlatformActions({}, { null }, {})
                    )
                }
            }
        }
        composeRule.waitForIdle()
    }

    private fun change(state: TrackingScreenState) {
        shown = state
        composeRule.waitForIdle()
    }

    /** The top of [bars] is the status bar's, the rest the navigation bar's. */
    private fun dispatchInsets(bars: Insets = Insets.NONE, cutout: Rect? = null, captionBar: Int = 0) {
        val window = composeRule.activity.window.decorView
        val besideCutout = when {
            cutout == null -> Insets.NONE
            cutout.left > 0 && cutout.right < window.width -> Insets.of(0, cutout.bottom, 0, 0)
            cutout.left == 0 -> Insets.of(cutout.right, 0, 0, 0)
            else -> Insets.of(0, 0, window.width - cutout.left, 0)
        }
        val insets = WindowInsetsCompat.Builder()
            .setInsets(WindowInsetsCompat.Type.statusBars(), Insets.of(0, bars.top, 0, 0))
            .setInsets(WindowInsetsCompat.Type.navigationBars(), Insets.of(bars.left, 0, bars.right, bars.bottom))
            .setInsets(WindowInsetsCompat.Type.captionBar(), Insets.of(0, captionBar, 0, 0))
            .setInsets(WindowInsetsCompat.Type.displayCutout(), besideCutout)
            .setDisplayCutout(cutout?.let { DisplayCutoutCompat(besideCutout.toRect(), listOf(it)) })
            .build()
        composeRule.runOnUiThread { ViewCompat.dispatchApplyWindowInsets(window, insets) }
        composeRule.waitForIdle()
    }

    private fun Insets.toRect() = Rect(left, top, right, bottom)

    private fun showMessage(text: String) {
        composeRule.runOnUiThread { scope.launch { snackBarHostState.showSnackbar(text) } }
        composeRule.waitForIdle()
    }

    /** Moves the map by hand, which shows Re-center. */
    private fun moveMap() {
        listOf(
            { camera.startByHand() },
            { camera.moveByHandTo(CameraPosition.fromLatLngZoom(LatLng(0.0, 0.0), 15f)) },
            { camera.comeToRest() }
        ).forEach { step ->
            composeRule.runOnUiThread(step)
            composeRule.waitForIdle()
        }
    }

    // Robolectric's default density: a dp is a pixel, as in the insets and the map's padding.
    private val window: DpRect
        get() = with(composeRule.activity.window.decorView) { DpRect(0.dp, 0.dp, width.dp, height.dp) }

    private fun card(): DpRect = composeRule.onNodeWithTag(METRICS_CARD_TAG).getBoundsInRoot()

    private fun back(): DpRect = composeRule.onNodeWithContentDescription("Back").getBoundsInRoot()

    private fun mapView(): DpRect = composeRule.onNodeWithContentDescription("Switch to 3D").getBoundsInRoot()

    /** Both zoom buttons. */
    private fun zoom(): DpRect {
        val (zoomIn, zoomOut) = listOf("Zoom in", "Zoom out")
            .map { composeRule.onNodeWithContentDescription(it).getBoundsInRoot() }
        listOf(zoomIn, zoomOut).forEach { assertEquals(48.dp to 48.dp, it.width to it.height) }
        assertEquals(zoomIn.left to zoomIn.bottom, zoomOut.left to zoomOut.top)
        return DpRect(zoomIn.left, zoomIn.top, zoomOut.right, zoomOut.bottom)
    }

    private fun chip(): DpRect = composeRule.onNodeWithTag(TRACKING_CHIP_TAG).getBoundsInRoot()

    private fun finishCard(): DpRect = composeRule.onNodeWithTag(FINISH_CARD_TAG).getBoundsInRoot()

    private fun button(@StringRes label: Int): DpRect =
        composeRule.onNode(hasText(composeRule.activity.getString(label)) and hasClickAction()).getBoundsInRoot()

    private fun mapPadding(side: Int): Dp = assertNotNull(fakeMap.padding, "the map has a padding")[side].dp

    private fun logo(): DpRect {
        val bottom = window.bottom - mapPadding(BOTTOM)
        return DpRect(mapPadding(LEFT), bottom - 26.dp, mapPadding(LEFT) + 70.dp, bottom)
    }

    /** Where the map shows its target, the location. */
    private fun locationY(): Dp = (mapPadding(TOP) + window.bottom - mapPadding(BOTTOM)) / 2

    private fun assertNear(expected: Dp, actual: Dp, what: String) =
        assertTrue(abs((expected - actual).value) <= 1f, "$what is $actual, not $expected")

    private fun assertCentred(rect: DpRect, what: String) =
        assertNear(window.width / 2, (rect.left + rect.right) / 2, "the centre of $what")

    private fun overlap(a: DpRect, b: DpRect) =
        a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom

    /** All of [parts] are inside the window and none covers another or the logo. */
    private fun assertNothingCovered(parts: Map<String, DpRect>) {
        val all = (parts + ("the logo" to logo())).toList()
        all.forEachIndexed { index, (name, rect) ->
            assertTrue(
                rect.left >= 0.dp && rect.top >= 0.dp && rect.right <= window.right && rect.bottom <= window.bottom,
                "$name is inside the window: $rect"
            )
            all.drop(index + 1).forEach { (other, otherRect) ->
                assertTrue(!overlap(rect, otherRect), "$name $rect and $other $otherRect")
            }
        }
    }

    private fun assertMapControls(parts: Map<String, DpRect>) = assertNothingCovered(
        mapOf("the card" to card(), "Back" to back(), "2D/3D" to mapView(), "the zoom buttons" to zoom()) + parts
    )

    @Test
    fun `the card is one row, centred at the top and 420 wide, with Back and 2D and 3D level at its sides`() {
        show(RECORDING)

        assertNear(12.dp, card().top, "the card's top")
        assertNear(420.dp, card().width, "the card's width")
        assertCentred(card(), "the card")
        val cells = listOf("Distance", "Time", "Speed", "Calories")
            .map { composeRule.onNodeWithText(it).getBoundsInRoot().top }
        assertEquals(1, cells.distinct().size, "the cells are in one row: $cells")
        assertEquals(DpRect(16.dp, 12.dp, 64.dp, 60.dp), back())
        assertEquals(DpRect(window.right - 64.dp, 12.dp, window.right - 16.dp, 60.dp), mapView())
    }

    @Test
    fun `the chip is centred under the card`() {
        show(PAUSED)

        assertCentred(chip(), "the chip")
        assertNear(card().bottom + 8.dp, chip().top, "the chip's top")
        change(WAITING)
        assertCentred(chip(), "the chip")
    }

    @Test
    fun `the controls are at the bottom right, 320 wide, and the logo is at the bottom left`() {
        show(RECORDING)

        val pause = button(R.string.btn_tracking_pause)
        val stop = button(R.string.btn_tracking_stop)
        assertNear(window.right - 16.dp, stop.right, "Stop's right")
        assertNear(window.bottom - 16.dp, stop.bottom, "Stop's bottom")
        assertNear(320.dp, stop.right - pause.left, "the width")
        assertEquals(pause.top to pause.width, stop.top to stop.width)
        assertNear(56.dp, stop.height, "the height")
        assertEquals(16.dp to 16.dp, mapPadding(LEFT) to mapPadding(BOTTOM))
        assertMapControls(mapOf("Pause" to pause, "Stop" to stop))
    }

    @Test
    fun `the finish card is centred at the bottom, 420 wide, beside the logo`() {
        show(COMPLETED)

        assertCentred(finishCard(), "the finish card")
        assertNear(420.dp, finishCard().width, "the width")
        assertNear(window.bottom - 16.dp, finishCard().bottom, "the bottom")
        assertEquals(16.dp, mapPadding(BOTTOM))
        assertMapControls(mapOf("the finish card" to finishCard()))
        assertTrue(locationY() > card().bottom && locationY() < finishCard().top, "the location is at ${locationY()}")
    }

    @Test
    fun `the location is in the middle of the free part in 2D and in the lower third in 3D`() {
        show(RECORDING)
        assertNear((card().bottom + window.bottom - 16.dp) / 2, locationY(), "the location in 2D")
        assertEquals(mapPadding(LEFT), mapPadding(RIGHT))

        change(RECORDING.copy(knownMapViewMode = MapViewMode.ThreeD))

        assertTrue(locationY() > window.height * 2 / 3, "the location is at ${locationY()} of ${window.height}")
        assertEquals(16.dp, mapPadding(BOTTOM), "the logo stays where it is")
    }

    @Test
    fun `a cutout beside no control moves nothing, on either side`() {
        show(RECORDING)
        moveMap()
        val parts = { listOf(back(), mapView(), card(), button(R.string.btn_tracking_stop), logo()) }
        val before = parts()

        listOf(Rect(0, 150, 48, 250), Rect(843, 150, 891, 250)).forEach { cutout ->
            dispatchInsets(cutout = cutout)
            assertEquals(before, parts(), "the cutout is at $cutout")
        }
    }

    @Test
    fun `what is level with a cutout is beside it, on either side`() {
        show(PAUSED)
        moveMap()

        dispatchInsets(cutout = Rect(0, 0, 60, 411))
        assertEquals(60.dp, back().left)
        assertEquals(60.dp, mapPadding(LEFT), "the logo's left")
        assertNear(window.right - 16.dp, mapView().right, "the other side")

        dispatchInsets(cutout = Rect(831, 0, 891, 411))
        assertEquals(16.dp to 16.dp, back().left to mapPadding(LEFT))
        listOf(mapView(), button(R.string.btn_tracking_stop), zoom()).forEach {
            assertNear(831.dp, it.right, "the right")
        }

        dispatchInsets(cutout = Rect(831, 0, 891, 80))
        assertNear(831.dp, mapView().right, "2D/3D, beside the cutout in its corner")
        assertNear(window.right - 16.dp, button(R.string.btn_tracking_stop).right, "Stop, away from it")
    }

    private fun assertTopRowAt(top: Dp) =
        assertEquals(listOf(top, top, top), listOf(card().top, back().top, mapView().top))

    @Test
    fun `nothing is under the navigation bar`() {
        show(RECORDING)

        dispatchInsets(bars = Insets.of(0, 0, 48, 24))

        assertTopRowAt(12.dp)
        assertNear(window.right - 48.dp, mapView().right, "2D/3D")
        val stop = button(R.string.btn_tracking_stop)
        assertNear(window.right - 48.dp, stop.right, "Stop's right")
        assertNear(window.bottom - 24.dp, stop.bottom, "Stop's bottom")
        assertEquals(24.dp, mapPadding(BOTTOM))
    }

    @Test
    fun `a status bar that shows for a moment does not move the card, also with the sheet open`() {
        show(PAUSED)
        val padding = fakeMap.padding

        dispatchInsets(bars = Insets.of(0, 28, 0, 0))
        assertTopRowAt(12.dp)

        change(PAUSED.copy(stopRequest = StopRequest(wasRecording = false)))
        dispatchInsets(bars = Insets.NONE)
        assertTopRowAt(12.dp)
        dispatchInsets(bars = Insets.of(0, 28, 0, 0))
        assertTopRowAt(12.dp)
        assertEquals(padding, fakeMap.padding)
    }

    @Test
    fun `nothing is under a cutout at the top`() {
        show(RECORDING)

        dispatchInsets(cutout = Rect(400, 0, 480, 40))

        assertTopRowAt(40.dp)
    }

    @Test
    fun `nothing is under a window's caption bar`() {
        show(RECORDING)

        dispatchInsets(captionBar = 42)

        assertTopRowAt(42.dp)
    }

    @Test
    fun `in split screen, where the system keeps the status bar, nothing is under it`() {
        shadowOf(composeRule.activity).setInMultiWindowMode(true)
        show(RECORDING)

        dispatchInsets(bars = Insets.of(0, 28, 0, 0))

        assertTopRowAt(28.dp)
    }

    @Test
    fun `the zoom buttons are above the controls, or above the finish card at its right edge`() {
        show(RECORDING)

        val stop = button(R.string.btn_tracking_stop)
        assertNear(stop.right, zoom().right, "the right")
        assertNear(stop.top - 8.dp, zoom().bottom, "the bottom")
        assertMapControls(mapOf("Stop" to stop))

        change(COMPLETED)
        assertNear(finishCard().right, zoom().right, "the right, over the finish card")
        assertNear(finishCard().top - 8.dp, zoom().bottom, "the bottom, over the finish card")
        assertMapControls(mapOf("the finish card" to finishCard()))

        change(NOT_STARTED)
        composeRule.onNodeWithContentDescription("Zoom in").assertDoesNotExist()
    }

    @Test
    fun `Re-center is left of the zoom buttons and does not move the map or them`() {
        show(PAUSED)
        val padding = fakeMap.padding
        val zoom = zoom()

        moveMap()

        val recenter = button(R.string.btn_map_recenter)
        val stop = button(R.string.btn_tracking_stop)
        assertEquals(zoom, zoom())
        assertNear(zoom.left - 8.dp, recenter.right, "the right")
        assertNear(stop.top - 8.dp, recenter.bottom, "the bottom")
        assertEquals(padding, fakeMap.padding)
        assertMapControls(mapOf("Re-center" to recenter, "Stop" to stop, "the chip" to chip()))
    }

    @Test
    fun `a message is centred under the chip and covers nothing`() {
        show(PAUSED)
        moveMap()
        val padding = fakeMap.padding

        showMessage(ERROR)

        val message = composeRule.onNodeWithText(ERROR).getBoundsInRoot()
        assertTrue(message.top > chip().bottom, "$message is under the chip, ${chip()}")
        assertMapControls(
            mapOf(
                "the message" to message,
                "the chip" to chip(),
                "Re-center" to button(R.string.btn_map_recenter),
                "Resume" to button(R.string.btn_tracking_resume)
            )
        )
        assertEquals(padding, fakeMap.padding)
    }

    @Test
    fun `not started has the message under Back and Start at the bottom right`() {
        show(NOT_STARTED)

        val message = composeRule.onNodeWithText("Location permission is off.").getBoundsInRoot()
        val start = button(R.string.btn_tracking_start)
        assertEquals(DpRect(16.dp, 12.dp, 64.dp, 60.dp), back())
        assertTrue(message.top > back().bottom && message.left < back().right, "$message is under Back")
        assertNear(window.right - 16.dp, start.right, "Start's right")
        assertNear(320.dp, start.width, "Start's width")
        assertNothingCovered(mapOf("Back" to back(), "the message" to message, "Start" to start))
    }

    // region the largest text size on a low screen

    @Test
    @Config(qualifiers = LOW_PHONE)
    fun `at the largest text size the card has two rows, the buttons stack and nothing covers another`() {
        show(RECORDING, fontScale = 2f)
        dispatchInsets(bars = Insets.of(0, 24, 0, 24), cutout = Rect(0, 130, 48, 230))

        listOf(PAUSED, WAITING, RECORDING).forEach { state ->
            change(state)
            val first =
                button(if (state == PAUSED) R.string.btn_tracking_resume else R.string.btn_tracking_pause)
            val stop = button(R.string.btn_tracking_stop)
            assertTrue(state != PAUSED || stop.top >= first.bottom, "Stop at $stop is under $first")
            val chip = if (state == RECORDING) emptyMap() else mapOf("the chip" to chip())
            assertMapControls(mapOf("the first button" to first, "Stop" to stop) + chip)
        }
        val (distance, calories) = listOf("Distance", "Calories").map { label ->
            composeRule.onNodeWithText(label).performScrollTo().assertIsDisplayed().getBoundsInRoot()
        }
        assertTrue(distance.right <= calories.left, "two columns")
    }

    @Test
    @Config(qualifiers = LOW_PHONE)
    fun `at the largest text size Re-center has a place of its own`() {
        show(PAUSED, fontScale = 2f)
        dispatchInsets(bars = Insets.of(0, 24, 0, 24))
        moveMap()

        listOf(PAUSED, WAITING).forEach { state ->
            change(state)
            assertMapControls(
                mapOf(
                    "Re-center" to button(R.string.btn_map_recenter),
                    "Stop" to button(R.string.btn_tracking_stop),
                    "the chip" to chip()
                )
            )
        }
        change(COMPLETED)
        assertMapControls(
            mapOf("Re-center" to button(R.string.btn_map_recenter), "the finish card" to finishCard())
        )
    }

    @Test
    @Config(qualifiers = LOW_PHONE)
    fun `at the largest text size a long message covers no button and not the logo, and scrolls`() {
        show(PAUSED, fontScale = 2f)
        dispatchInsets(bars = Insets.of(0, 24, 0, 24))
        showMessage(LONG_MESSAGE)

        val area = composeRule.onNode(SCROLLS and !hasAnyAncestor(hasTestTag(METRICS_CARD_TAG))).getBoundsInRoot()

        assertNothingCovered(
            mapOf(
                "the messages" to area,
                "Back" to back(),
                "2D/3D" to mapView(),
                "Resume" to button(R.string.btn_tracking_resume),
                "Stop" to button(R.string.btn_tracking_stop)
            )
        )
    }

    @Test
    @Config(qualifiers = LOW_PHONE)
    fun `at the largest text size the sheet is centred, 420 wide, and all of it can be reached`() {
        show(PAUSED.copy(stopRequest = StopRequest(wasRecording = false)), fontScale = 2f)

        listOf(R.string.btn_stop_sheet_save, R.string.btn_tracking_resume, R.string.btn_tracking_discard).forEach {
            val inSheet = composeRule.onNode(
                hasText(composeRule.activity.getString(it)) and hasClickAction() and hasAnyAncestor(isDialog())
            )
            val bounds = inSheet.performScrollTo().assertIsDisplayed().getBoundsInRoot()
            assertCentred(bounds, "the button")
            assertNear((420 - 32).dp, bounds.width, "the button's width")
        }
    }

    @Test
    @Config(qualifiers = LOW_WINDOW)
    fun `at the largest text size all of the way to the location settings can be read`() {
        // A dialog's window has the system's text size, not the composition's.
        RuntimeEnvironment.setFontScale(2f)
        composeRule.activityRule.scenario.recreate()
        composeRule.setContent { TrailMetricsTheme { LocationRefusedForGoodDialog({}, {}) } }
        composeRule.waitForIdle()

        val text = composeRule.activity.getString(CoreUiR.string.permission_location_denied_text)
        val layouts = mutableListOf<TextLayoutResult>()
        composeRule.onNodeWithText(text).performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
        assertFalse(layouts.single().didOverflowHeight, "the text is cut and does not scroll")
    }

    // endregion

    internal companion object {
        const val PHONE = "en-rIE-w891dp-h411dp-land"
        const val LOW_PHONE = "en-rIE-w640dp-h360dp-land"
        private const val LOW_WINDOW = "en-rIE-w640dp-h240dp-land"

        private const val LEFT = 0
        private const val TOP = 1
        private const val RIGHT = 2
        private const val BOTTOM = 3
        private const val ERROR = "Something went wrong."
        private const val LONG_MESSAGE =
            "Notifications are off, so the recording has no notification and no Stop button outside of the app."

        private val SCROLLS = SemanticsMatcher.keyIsDefined(SemanticsActions.ScrollBy)

        private val START = Coordinates(latitude = 52.520, longitude = 13.405)
        private val METRICS = TrackingMetrics(
            elapsedMillis = 0L,
            lastUpdateElapsedRealtimeMillis = 0L,
            distanceMeters = 12_340.0,
            path = listOf(START, Coordinates(latitude = 52.523, longitude = 13.401)),
            currentSpeedMetersPerSecond = 2.9f
        )
        private val RECORDING = TrackingScreenState(
            trackingState = TrackingState.Tracking(METRICS),
            calories = 1_231.0,
            knownMapViewMode = MapViewMode.TwoD
        )
        private val WAITING = TrackingScreenState(
            trackingState = TrackingState.Tracking(METRICS.copy(path = listOf(START))),
            knownMapViewMode = MapViewMode.TwoD
        )
        private val PAUSED = TrackingScreenState(
            trackingState = TrackingState.Paused(METRICS),
            calories = 1_231.0,
            knownMapViewMode = MapViewMode.TwoD
        )
        private val COMPLETED = TrackingScreenState(
            trackingState = TrackingState.Finished(METRICS),
            calories = 1_231.0,
            knownMapViewMode = MapViewMode.TwoD
        )
        private val NOT_STARTED = TrackingScreenState(
            notStartedReason = NotStartedReason.PermissionRefused,
            knownMapViewMode = MapViewMode.TwoD
        )
    }
}
