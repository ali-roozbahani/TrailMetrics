package dev.roozbahani.trailmetrics.feature.route

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.activity.ComponentActivity
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertHeightIsEqualTo
import androidx.compose.ui.test.assertWidthIsEqualTo
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.ui.R as CoreR
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * The panel's buttons and the type selector as `design/route/spec.md`, "Layout (both platforms)", draws them, and the
 * labels of every state (D17): "Generate route", "Start" (with the play icon in route.empty-type and route.routed),
 * "Reset" and "Try again", each button 48 dp tall; the type selector a track in `surface-variant` with the icon above
 * each label and the selected segment filled `primary`. The labels are the spec's own words, so a changed string
 * fails here. The stateless screen is shown with no map.
 */
@RunWith(RobolectricTestRunner::class)
// The colors are read from the window drawn to a bitmap, which has pixels only with the native graphics.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class RouteButtonsAndSelectorTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private lateinit var colorScheme: ColorScheme

    private fun show(state: RouteState, isDarkTheme: Boolean = false) {
        composeRule.setContent {
            TrailMetricsTheme(darkTheme = isDarkTheme) {
                colorScheme = MaterialTheme.colorScheme
                CompositionLocalProvider(LocalInspectionMode provides true) {
                    RouteScreen(
                        state = state,
                        onAction = {},
                        snackBarHostState = remember { SnackbarHostState() },
                        showProfileSheet = false,
                        onShowProfileSheetChange = {}
                    )
                }
            }
        }
        composeRule.waitForIdle()
    }

    private val inPanel = hasAnyAncestor(hasTestTag(ROUTE_PANEL_TAG))

    /** The panel's button labelled exactly [label]. */
    private fun button(label: String): SemanticsNodeInteraction =
        composeRule.onNode(hasText(label) and hasClickAction() and inPanel).assertExists()

    private fun assertButtons(vararg labels: String) {
        labels.forEach { button(it).assertHeightIsEqualTo(BUTTON_HEIGHT) }
    }

    private fun assertNoOldLabels() {
        OLD_LABELS.forEach { composeRule.onNodeWithText(it).assertDoesNotExist() }
    }

    /** The play icon, 24 dp, is drawn inside Start, at the left of its label. */
    private fun assertStartHasThePlayIcon() {
        val start = button(START_LABEL).fetchSemanticsNode().boundsInWindow
        val icon = composeRule.onNodeWithTag(ROUTE_START_ICON_TAG, useUnmergedTree = true)
            .assertExists()
            .assertWidthIsEqualTo(ROUTE_ICON_SIZE)
            .assertHeightIsEqualTo(ROUTE_ICON_SIZE)
            .fetchSemanticsNode()
            .boundsInWindow
        val label = composeRule.onNodeWithText(START_LABEL, useUnmergedTree = true).fetchSemanticsNode().boundsInWindow
        assertTrue(start.contains(icon.center), "the play icon $icon is inside Start $start")
        assertTrue(icon.right <= label.left, "the play icon $icon is left of the label $label")
    }

    @Test
    fun `route empty-type shows Start with the play icon, 48 dp tall`() {
        show(EMPTY_TYPE)

        assertButtons(START_LABEL)
        assertStartHasThePlayIcon()
        assertNoOldLabels()
    }

    @Test
    fun `route placing shows Reset, 48 dp tall`() {
        show(PLACING)

        assertButtons(RESET_LABEL)
        assertNoOldLabels()
    }

    @Test
    fun `route ready shows Reset and Generate route with no icon, 48 dp tall`() {
        show(READY)

        assertButtons(RESET_LABEL, GENERATE_LABEL)
        composeRule.onNodeWithTag(ROUTE_START_ICON_TAG, useUnmergedTree = true).assertDoesNotExist()
        assertNoOldLabels()
    }

    @Test
    fun `route routed shows Reset and Start with the play icon, 48 dp tall, Start the wider`() {
        show(ROUTED)

        assertButtons(RESET_LABEL, START_LABEL)
        assertStartHasThePlayIcon()
        val reset = button(RESET_LABEL).fetchSemanticsNode().boundsInWindow
        val start = button(START_LABEL).fetchSemanticsNode().boundsInWindow
        // design/route/index.html: Reset takes one part of the row, Start two.
        assertTrue(reset.right <= start.left && start.width > reset.width, "Reset $reset, then the wider Start $start")
        assertNoOldLabels()
    }

    @Test
    fun `route error-offline shows Reset and Try again, 48 dp tall`() {
        show(FAILED)

        assertButtons(RESET_LABEL, TRY_AGAIN_LABEL)
        assertNoOldLabels()
    }

    @Test
    fun `the routed distance has one decimal in the locale's unit`() {
        show(ROUTED)

        // 4200 m in en-US: 2.6097 mi.
        composeRule.onNode(hasText("2.6 mi") and inPanel).assertExists()
    }

    @Test
    fun `the type selector is a surface-variant track, each icon above its label, the selected one primary`() {
        assertTypeSelector(isDarkTheme = false)
    }

    @Test
    fun `the type selector keeps its colors in the dark theme`() {
        assertTypeSelector(isDarkTheme = true)
    }

    private fun assertTypeSelector(isDarkTheme: Boolean) {
        show(EMPTY_TYPE, isDarkTheme = isDarkTheme)

        val track = composeRule.onNodeWithTag(ROUTE_TYPE_SELECTOR_TAG)
            .assertExists()
            .fetchSemanticsNode()
            .boundsInWindow
        val trackPixel = windowPixel(x = track.left + EDGE_PX, y = track.center.y)
        assertEquals(colorScheme.surfaceVariant.toArgb(), trackPixel, "the track's color")

        val iconNodes = composeRule.onAllNodesWithTag(ROUTE_TYPE_ICON_TAG, useUnmergedTree = true)
        repeat(ActivityType.entries.size) { iconNodes[it].assertWidthIsEqualTo(ROUTE_ICON_SIZE) }
        val icons = iconNodes
            .fetchSemanticsNodes()
            .map { it.boundsInWindow }
        assertEquals(ActivityType.entries.size, icons.size, "one icon per type")
        ActivityType.entries.forEach { type ->
            val segment = composeRule.onNodeWithText(labelOf(type)).fetchSemanticsNode().boundsInWindow
            val label = composeRule.onNodeWithText(labelOf(type), useUnmergedTree = true)
                .fetchSemanticsNode()
                .boundsInWindow
            val icon = icons.single { segment.contains(it.center) }
            assertTrue(icon.bottom <= label.top, "$type: the icon $icon is above the label $label")
            assertTrue(
                kotlin.math.abs(icon.center.x - label.center.x) <= 1f,
                "$type: the icon $icon is centered over the label $label"
            )
            assertTrue(track.contains(segment.center), "$type: the segment is in the track")
            val segmentPixel = windowPixel(x = segment.left + segment.height / 4, y = segment.center.y)
            val expected = if (type == SELECTED) colorScheme.primary else colorScheme.surfaceVariant
            assertEquals(expected.toArgb(), segmentPixel, "$type's segment color")
        }
    }

    /** The window drawn to a bitmap, read at ([x], [y]), in pixels of the window. */
    private fun windowPixel(x: Float, y: Float): Int {
        var pixel = 0
        composeRule.runOnUiThread {
            val window = composeRule.activity.window.decorView
            val bitmap = Bitmap.createBitmap(window.width, window.height, Bitmap.Config.ARGB_8888)
            window.draw(Canvas(bitmap))
            pixel = bitmap.getPixel(x.toInt(), y.toInt())
            bitmap.recycle()
        }
        return pixel
    }

    private fun labelOf(type: ActivityType): String = composeRule.activity.getString(
        when (type) {
            ActivityType.Running -> CoreR.string.activity_type_running
            ActivityType.Cycling -> CoreR.string.activity_type_cycling
            ActivityType.Walking -> CoreR.string.activity_type_walking
        }
    )

    private fun Rect.contains(point: androidx.compose.ui.geometry.Offset): Boolean =
        point.x in left..right && point.y in top..bottom

    private companion object {
        // The spec's labels (D17), as the user reads them.
        const val GENERATE_LABEL = "Generate route"
        const val START_LABEL = "Start"
        const val RESET_LABEL = "Reset"
        const val TRY_AGAIN_LABEL = "Try again"
        val OLD_LABELS = listOf("Generate Route", "Start Tracking", "Reset route")

        val BUTTON_HEIGHT = 48.dp

        /** Pixels from the track's left edge: inside its rounded ends at its vertical center, left of the segments. */
        const val EDGE_PX = 4f

        val SELECTED = ActivityType.Cycling
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val WAYPOINTS = listOf(
            RoutePoint(Coordinates(latitude = 52.521, longitude = 13.406), order = 0),
            RoutePoint(Coordinates(latitude = 52.522, longitude = 13.407), order = 1),
            RoutePoint(Coordinates(latitude = 52.523, longitude = 13.408), order = 2)
        )
        val EMPTY_TYPE = RouteState(startPoint = START, selectedActivityType = SELECTED)
        val PLACING = EMPTY_TYPE.copy(waypoints = WAYPOINTS.take(2))
        val READY = EMPTY_TYPE.copy(waypoints = WAYPOINTS)
        val ROUTED = READY.copy(
            generatedRoute = Route(points = listOf(RoutePoint(START, 0)) + WAYPOINTS, distanceMeters = 4200.0)
        )
        val FAILED = READY.copy(generationError = GenerationError.NoConnection)
    }
}

