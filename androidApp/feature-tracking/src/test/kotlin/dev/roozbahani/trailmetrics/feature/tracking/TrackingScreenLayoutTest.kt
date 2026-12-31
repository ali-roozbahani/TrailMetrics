package dev.roozbahani.trailmetrics.feature.tracking

import android.view.View
import android.view.ViewGroup
import androidx.activity.ComponentActivity
import androidx.annotation.StringRes
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.route.DrawnPath
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** Where `design/tracking/spec.md`, "Layout" and "Edge cases", puts what covers the map, in portrait. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // Text has its real width only with it.
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp", shadows = [ShadowMapView::class])
class TrackingScreenLayoutTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()
    private val snackBarHostState = SnackbarHostState()
    private lateinit var scope: CoroutineScope

    private var shown by mutableStateOf(TrackingScreenState())
    private var elapsed by mutableLongStateOf(0L)
    private var isShown by mutableStateOf(true)

    @Before
    fun setUp() {
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = fakeMap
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
                    if (isShown) {
                        TrackingScreen(
                            state = shown,
                            liveValues = TrackingLiveValues(elapsedMillis = { elapsed }, compassHeading = { null }),
                            onAction = {},
                            initialStartPoint = START,
                            snackBarHostState = snackBarHostState,
                            platformActions = PLATFORM_ACTIONS
                        )
                    }
                }
            }
        }
        composeRule.waitForIdle()
    }

    private fun screen(): DpRect = composeRule.onRoot().getBoundsInRoot()

    private fun card(): DpRect = composeRule.onNodeWithTag(METRICS_CARD_TAG).getBoundsInRoot()

    private fun back(): DpRect = composeRule.onNodeWithContentDescription("Back").getBoundsInRoot()

    private fun chip(): DpRect = composeRule.onNodeWithTag(TRACKING_CHIP_TAG).getBoundsInRoot()

    private fun button(@StringRes label: Int): DpRect =
        composeRule.onNode(hasText(composeRule.activity.getString(label)) and hasClickAction()).getBoundsInRoot()

    private fun cell(label: String): DpRect = composeRule.onNodeWithText(label).getBoundsInRoot()

    private fun mapPadding(side: Int): Dp =
        with(composeRule.density) { assertNotNull(fakeMap.padding, "the map has a padding")[side].toDp() }

    private fun assertNear(expected: Dp, actual: Dp, what: String) =
        assertTrue(abs((expected - actual).value) <= 1f, "$what is $actual, not $expected")

    private fun assertLogoAbove(controls: DpRect) {
        assertNear(screen().bottom - controls.top + 8.dp, mapPadding(BOTTOM), "the line the logo sits on")
        assertNear(12.dp, mapPadding(LEFT), "the logo's left")
    }

    private fun dispatchSystemBars(top: Dp, bottom: Dp) {
        val insets = with(composeRule.density) { Insets.of(0, top.roundToPx(), 0, bottom.roundToPx()) }
        composeRule.runOnUiThread {
            ViewCompat.dispatchApplyWindowInsets(
                composeRule.activity.window.decorView,
                WindowInsetsCompat.Builder().setInsets(WindowInsetsCompat.Type.systemBars(), insets).build()
            )
        }
        composeRule.waitForIdle()
    }

    @Test
    fun `the card is one row of four cells at the top, 12 from the sides`() {
        show(RECORDING)

        assertNear(12.dp, card().left, "the card's left")
        assertNear(screen().right - 12.dp, card().right, "the card's right")
        assertNear(4.dp, card().top, "the card's top")
        val cells = listOf("Distance", "Time", "Speed", "Calories").map(::cell)
        assertEquals(1, cells.map { it.top }.distinct().size, "the cells are in one row: $cells")
        cells.zipWithNext { left, right -> assertTrue(left.right <= right.left, "$left is left of $right") }
    }

    @Test
    fun `Back and the 2D and 3D button are round buttons of 48 under the card, level with each other`() {
        show(PAUSED)

        val back = back()
        assertEquals(48.dp to 48.dp, back.width to back.height)
        assertNear(12.dp, back.left, "Back's left")
        assertTrue(back.top >= card().bottom, "Back at ${back.top} is under the card, which ends at ${card().bottom}")
        val mapView = composeRule.onNodeWithContentDescription("Switch to 3D").getBoundsInRoot()
        assertEquals(48.dp to 48.dp, mapView.width to mapView.height)
        assertNear(screen().right - 12.dp, mapView.right, "the right margin of the 2D and 3D button")
        assertEquals(back.top, mapView.top)
        assertTrue(chip().right <= screen().right - 60.dp, "the chip leaves the right end of the row free")
    }

    @Test
    fun `the chips are centred under the card, level with Back`() {
        show(PAUSED)
        composeRule.onNodeWithText("Paused").assertExists()
        assertChipCentred()

        shown = WAITING
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Finding your location…").assertExists()
        assertChipCentred()

        shown = RECORDING
        composeRule.waitForIdle()
        composeRule.onNodeWithTag(TRACKING_CHIP_TAG).assertDoesNotExist()
    }

    private fun assertChipCentred() {
        assertNear(screen().width / 2, (chip().left + chip().right) / 2, "the chip's centre")
        assertNear((back().top + back().bottom) / 2, (chip().top + chip().bottom) / 2, "the chip's middle")
    }

    @Test
    fun `the controls are two equal buttons of 56, 12 from the sides and 24 from the bottom`() {
        show(RECORDING)
        assertControls(button(R.string.btn_tracking_pause), button(R.string.btn_tracking_stop))

        shown = PAUSED
        composeRule.waitForIdle()
        assertControls(button(R.string.btn_tracking_resume), button(R.string.btn_tracking_stop))
    }

    private fun assertControls(first: DpRect, stop: DpRect) {
        assertNear(56.dp, first.height, "the height")
        assertNear(first.width, stop.width, "Stop's width")
        assertEquals(first.top, stop.top)
        assertNear(12.dp, first.left, "the left margin")
        assertNear(screen().right - 12.dp, stop.right, "the right margin")
        assertNear(screen().bottom - 24.dp, stop.bottom, "the bottom margin")
        assertLogoAbove(first)
    }

    @Test
    fun `the map fills the screen behind the bars, and its padding is what covers it`() {
        show(RECORDING)
        dispatchSystemBars(top = 30.dp, bottom = 48.dp)

        assertNear(34.dp, card().top, "the card's top, below the status bar")
        val stop = button(R.string.btn_tracking_stop)
        assertNear(screen().bottom - 48.dp, stop.bottom, "the controls, above a high navigation bar")
        assertLogoAbove(stop)
        assertNear(back().bottom, mapPadding(TOP), "the map's top padding")
        val map = assertNotNull(findView { it is com.google.android.gms.maps.MapView }, "the map")
        val root = composeRule.activity.window.decorView
        assertEquals(root.width to root.height, map.width to map.height)
    }

    /** Moves the map by hand, which shows Re-center, and returns the button's place. */
    private fun recenterAfterMove(fontScale: Float = 1f): DpRect {
        val camera = MovingCamera(fakeMap)
        show(RECORDING, fontScale)
        val padding = fakeMap.padding
        listOf(
            { camera.startByHand() },
            { camera.moveByHandTo(CameraPosition.fromLatLngZoom(LatLng(0.0, 0.0), 15f)) },
            { camera.comeToRest() }
        ).forEach { step ->
            composeRule.runOnUiThread(step)
            composeRule.waitForIdle()
        }
        assertEquals(padding, fakeMap.padding, "Re-center does not move the map")
        return button(R.string.btn_map_recenter)
    }

    @Test
    fun `Re-center is left of the zoom buttons, on the line of the logo`() {
        val recenter = recenterAfterMove()

        val pause = button(R.string.btn_tracking_pause)
        assertNear(48.dp, recenter.height, "the height")
        assertNear(zoomIn().left - 8.dp, recenter.right, "the gap to the zoom buttons")
        assertNear(zoomOut().bottom, recenter.bottom, "the bottom edge of the zoom buttons")
        assertNear(pause.top - 8.dp, recenter.bottom, "the gap to the controls")
        assertTrue(recenter.left > mapPadding(LEFT) + LOGO_WIDTH, "the logo is free: Re-center is at $recenter")
        assertLogoAbove(pause)
    }

    private fun zoomIn(): DpRect = composeRule.onNodeWithContentDescription("Zoom in").getBoundsInRoot()

    private fun zoomOut(): DpRect = composeRule.onNodeWithContentDescription("Zoom out").getBoundsInRoot()

    @Test
    fun `Zoom in and Zoom out are one group of two buttons of 48, above the controls at the right`() {
        show(RECORDING)
        assertZoomAbove(button(R.string.btn_tracking_stop))

        shown = WAITING
        composeRule.waitForIdle()
        assertZoomAbove(button(R.string.btn_tracking_stop))

        shown = PAUSED
        composeRule.waitForIdle()
        assertZoomAbove(button(R.string.btn_tracking_stop))

        shown = COMPLETED
        composeRule.waitForIdle()
        assertZoomAbove(composeRule.onNodeWithTag(FINISH_CARD_TAG).getBoundsInRoot())
    }

    private fun assertZoomAbove(bottomArea: DpRect) {
        listOf(zoomIn(), zoomOut()).forEach { assertEquals(48.dp to 48.dp, it.width to it.height) }
        assertEquals(zoomIn().bottom, zoomOut().top)
        assertNear(bottomArea.right, zoomOut().right, "the right edge")
        assertNear(bottomArea.top - 8.dp, zoomOut().bottom, "the gap under the buttons")
    }

    @Test
    fun `without a recording there are no zoom buttons`() {
        show(TrackingScreenState(notStartedReason = NotStartedReason.PermissionRefused))

        composeRule.onNodeWithContentDescription("Zoom in").assertDoesNotExist()
        composeRule.onNodeWithContentDescription("Zoom out").assertDoesNotExist()
    }

    @Test
    @Config(qualifiers = "en-rIE-w360dp-h640dp")
    fun `at the largest text size the zoom buttons are clear of the 2D and 3D button and of the controls`() {
        show(PAUSED, fontScale = 2f)

        val mapView = composeRule.onNodeWithContentDescription("Switch to 3D").getBoundsInRoot()
        assertTrue(zoomIn().top >= mapView.bottom, "Zoom in at ${zoomIn()} is under the 2D and 3D button, $mapView")
        assertTrue(zoomOut().bottom <= button(R.string.btn_tracking_resume).top)
    }

    @Test
    @Config(qualifiers = "en-rIE-w360dp-h640dp")
    fun `at the largest text size Re-center keeps its icon and leaves the logo free`() {
        val recenter = recenterAfterMove(fontScale = 2f)

        val icon = composeRule.onNodeWithTag(RECENTER_ICON_TAG, useUnmergedTree = true).getBoundsInRoot()
        assertEquals(20.dp to 20.dp, icon.width to icon.height)
        assertTrue(icon.top >= recenter.top && icon.bottom <= recenter.bottom, "$icon is inside $recenter")
        assertTrue(recenter.left > mapPadding(LEFT) + LOGO_WIDTH, "the logo is free: Re-center is at $recenter")
        assertTrue(recenter.bottom <= button(R.string.btn_tracking_pause).top)
    }

    @Test
    fun `the map has none of the SDK's zoom buttons`() {
        show(RECORDING)

        assertEquals(false, fakeMap.zoomControlsEnabled)
    }

    @Test
    fun `an error message comes under the Back row, covers no control and does not move the map`() {
        show(RECORDING)
        val padding = fakeMap.padding

        composeRule.runOnUiThread { scope.launch { snackBarHostState.showSnackbar(ERROR) } }
        composeRule.waitForIdle()

        val message = composeRule.onNodeWithText(ERROR).getBoundsInRoot()
        assertTrue(message.top >= back().bottom, "the message at ${message.top} is under Back, ${back().bottom}")
        assertTrue(message.bottom < button(R.string.btn_tracking_stop).top)
        assertEquals(padding, fakeMap.padding)
    }

    @Test
    fun `not started shows Back at the top, the message under it and Start over the whole width`() {
        show(TrackingScreenState(notStartedReason = NotStartedReason.PermissionRefused))

        composeRule.onNodeWithTag(METRICS_CARD_TAG).assertDoesNotExist()
        assertNear(4.dp, back().top, "Back's top")
        val message = composeRule.onNodeWithText("Location permission is off.").getBoundsInRoot()
        assertTrue(message.top >= back().bottom, "the message is under Back")
        val start = button(R.string.btn_tracking_start)
        assertNear(screen().width - 24.dp, start.width, "Start's width")
        assertNear(56.dp, start.height, "Start's height")
        assertLogoAbove(start)
    }

    @Test
    fun `the finish card is at the bottom with Discard and Finish side by side, and the logo above it`() {
        show(COMPLETED)

        val card = composeRule.onNodeWithTag(FINISH_CARD_TAG).getBoundsInRoot()
        composeRule.onNodeWithText("Route completed").assertExists()
        assertNear(12.dp, card.left, "the finish card's left")
        assertNear(screen().bottom - 24.dp, card.bottom, "the finish card's bottom")
        val discard = button(R.string.btn_tracking_discard)
        val finish = button(R.string.btn_tracking_finish)
        assertEquals(discard.top, finish.top)
        assertNear(discard.width, finish.width, "Finish's width")
        assertTrue(discard.right < finish.left && finish.height >= 48.dp)
        assertLogoAbove(card)
        composeRule.onNodeWithTag(TRACKING_CHIP_TAG).assertDoesNotExist()
    }

    @Test
    fun `the logo is above the finish card also when the recording completes on the screen`() {
        show(RECORDING)

        shown = COMPLETED
        composeRule.waitForIdle()

        assertLogoAbove(composeRule.onNodeWithTag(FINISH_CARD_TAG).getBoundsInRoot())
    }

    @Test
    @Config(qualifiers = "en-rIE-w360dp-h640dp")
    fun `at the largest text size the card has two rows of two and the buttons stack`() {
        show(PAUSED, fontScale = 2f)

        val (distance, time) = cell("Distance") to cell("Time")
        val (speed, calories) = cell("Avg. Speed") to cell("Calories")
        assertEquals(distance.top, time.top)
        assertEquals(speed.top, calories.top)
        assertTrue(speed.top >= distance.bottom && distance.right <= time.left)
        assertTrue(calories.bottom <= card().bottom && calories.right <= card().right, "the card holds its cells")
        val resume = button(R.string.btn_tracking_resume)
        val stop = button(R.string.btn_tracking_stop)
        assertTrue(stop.top >= resume.bottom, "Stop is under Resume")
        assertNear(screen().width - 24.dp, resume.width, "Resume's width")
        assertTrue(back().bottom < resume.top, "the top and the bottom do not meet")
        assertLogoAbove(resume)
    }

    @Test
    fun `the screen stays on while Tracking is shown and may turn off once it is left`() {
        show(RECORDING)
        assertNotNull(findView { it.keepScreenOn }, "a view keeps the screen on")

        isShown = false
        composeRule.waitForIdle()

        assertEquals(null, findView { it.keepScreenOn })
    }

    @Test
    fun `a tick of the time reads nothing of the map and of the screen's state again`() {
        val path = CountedList(PATH)
        val plannedRoute = CountedList(PATH)
        show(
            TrackingScreenState(
                trackingState = TrackingState.Tracking(METRICS.copy(path = path)),
                plannedRoutePoints = plannedRoute
            )
        )
        composeRule.onNodeWithText("00:00").assertExists()
        assertTrue(path.reads > 0 && plannedRoute.reads > 0, "the screen and the map's content read the lists")
        val before = path.reads to plannedRoute.reads

        elapsed = 1_000L
        composeRule.waitForIdle()

        composeRule.onNodeWithText("00:01").assertExists()
        assertEquals(before, path.reads to plannedRoute.reads)
    }

    @Test
    fun `there is no location before the first fix and none when recording could not start`() {
        show(WAITING)
        assertEquals(emptyList(), fakeMap.markers)
        assertTrue(fakeMap.cameraMoves > 0, "the camera shows the start point")

        shown = TrackingScreenState(notStartedReason = NotStartedReason.LocationUnavailable)
        composeRule.waitForIdle()
        assertEquals(emptyList(), fakeMap.markers)

        shown = RECORDING
        composeRule.waitForIdle()
        val arrow = fakeMap.markers.single()
        assertTrue(arrow.isOnMap)
        assertEquals(PATH.last().latitude, assertNotNull(arrow.position).latitude)
        assertTrue(fakeMap.polylines.all { it.zIndex < arrow.zIndex }, "the arrow is above every line")
    }

    private fun findView(isWanted: (View) -> Boolean): View? {
        fun View.find(): View? = if (isWanted(this)) {
            this
        } else {
            (this as? ViewGroup)?.let { group ->
                (0 until group.childCount).firstNotNullOfOrNull { group.getChildAt(it).find() }
            }
        }
        return composeRule.activity.window.decorView.find()
    }

    private class CountedList<T>(private val items: List<T>) : AbstractList<T>() {
        var reads = 0
            private set

        override val size: Int
            get() {
                reads++
                return items.size
            }

        override fun get(index: Int): T {
            reads++
            return items[index]
        }
    }

    private companion object {
        const val LEFT = 0
        const val TOP = 1
        const val BOTTOM = 3

        /** A little more than the Maps SDK's logo is wide. */
        val LOGO_WIDTH = 80.dp
        const val ERROR = "Something went wrong."

        val START = Coordinates(latitude = 52.520, longitude = 13.405)
        val PATH = listOf(START, Coordinates(latitude = 52.523, longitude = 13.401))
        val METRICS = TrackingMetrics(
            elapsedMillis = 0L,
            lastUpdateElapsedRealtimeMillis = 0L,
            distanceMeters = 12_340.0,
            path = PATH,
            currentSpeedMetersPerSecond = 2.9f
        )
        val DRAWN_PATH = DrawnPath.of(emptyList()).after(METRICS)
        val RECORDING = TrackingScreenState(
            trackingState = TrackingState.Tracking(METRICS),
            drawnPath = DRAWN_PATH,
            calories = 1_231.0,
            knownMapViewMode = MapViewMode.TwoD
        )
        val WAITING = TrackingScreenState(
            trackingState = TrackingState.Tracking(METRICS.copy(path = listOf(START))),
            knownMapViewMode = MapViewMode.TwoD
        )
        val PAUSED = TrackingScreenState(
            trackingState = TrackingState.Paused(METRICS),
            calories = 1_231.0,
            knownMapViewMode = MapViewMode.TwoD
        )
        val COMPLETED = TrackingScreenState(
            trackingState = TrackingState.Finished(METRICS),
            calories = 1_231.0,
            knownMapViewMode = MapViewMode.TwoD
        )
        val PLATFORM_ACTIONS =
            TrackingPlatformActions(requestLocationAndStart = {}, saveSnapshot = { null }, navigateBack = {})
    }
}
