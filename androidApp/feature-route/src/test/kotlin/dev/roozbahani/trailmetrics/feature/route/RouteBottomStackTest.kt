package dev.roozbahani.trailmetrics.feature.route

import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.route.RepeatPosition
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
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * The bottom stack of `design/route/spec.md`, "Layout (both platforms)": the Google logo (drawn by the map at the
 * bottom of its padded area, at the left) and the zoom buttons (right) sit above the panel, and the panel never covers
 * them, in both themes and with large text ("Edge cases"). The map is rendered over [ShadowMapView]; [FakeGoogleMap]
 * keeps the padding the screen gives it and whether the SDK's zoom controls are on.
 */
@RunWith(RobolectricTestRunner::class)
// The map's markers draw bitmaps, which have pixels only with the native graphics.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w411dp-h891dp", shadows = [ShadowMapView::class])
class RouteBottomStackTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()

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

    /** The state [show] renders; the large-text case sets it again to go through every panel state. */
    private var shown by mutableStateOf(RouteState())

    private fun show(state: RouteState, isDarkTheme: Boolean = false, fontScale: Float = 1f) {
        shown = state
        composeRule.setContent {
            val density = LocalDensity.current
            CompositionLocalProvider(
                LocalDensity provides Density(density.density, fontScale),
                LocalInspectionMode provides false
            ) {
                TrailMetricsTheme(darkTheme = isDarkTheme) {
                    RouteScreen(
                        state = shown,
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

    private fun bounds(tag: String): DpRect = composeRule.onNodeWithTag(tag, useUnmergedTree = true).getBoundsInRoot()

    /** The map's bottom padding, in dp: the line the Google logo sits on. */
    private fun mapPaddingBottom(): Dp {
        val padding = assertNotNull(fakeMap.padding, "the screen gives the map a padding")
        return with(composeRule.density) { padding[PADDING_BOTTOM].toDp() }
    }

    private fun assertStackAbovePanel() {
        val screen = composeRule.onRoot().getBoundsInRoot()
        val panel = bounds(ROUTE_PANEL_TAG)
        val zoom = bounds(ROUTE_ZOOM_BUTTONS_TAG)
        val logoLine = screen.bottom - mapPaddingBottom()

        assertEquals(false, fakeMap.zoomControlsEnabled, "the SDK's zoom controls are off; the screen draws its own")
        assertTrue(zoom.bottom <= panel.top, "the zoom buttons end at ${zoom.bottom}, above the panel at ${panel.top}")
        assertTrue(zoom.right <= screen.right && zoom.left > screen.width / 2, "the zoom buttons are at the right")
        assertTrue(logoLine <= panel.top, "the logo's line ${logoLine} is above the panel at ${panel.top}")
        assertTrue(abs((logoLine - zoom.bottom).value) <= 1f, "the logo sits next to the zoom buttons (${logoLine})")
        assertTrue(zoom.height >= TOUCH_TARGET * 2 && zoom.width >= TOUCH_TARGET, "each zoom button is 48 dp: $zoom")
    }

    @Test
    fun `the logo and the zoom buttons sit above the panel in the light theme`() {
        show(ROUTED)

        assertStackAbovePanel()
    }

    @Test
    fun `the logo and the zoom buttons sit above the panel in the dark theme`() {
        show(ROUTED, isDarkTheme = true)

        assertStackAbovePanel()
    }

    @Test
    fun `before a route exists the logo and the zoom buttons sit above the panel with Generate route`() {
        show(PLACED)

        assertStackAbovePanel()
    }

    @Test
    fun `with large text the panel stays below half of the screen and covers neither`() {
        show(ROUTED, fontScale = LARGE_FONT_SCALE)

        LARGE_TEXT_STATES.forEach { (name, state) ->
            shown = state
            composeRule.waitForIdle()

            val screen = composeRule.onRoot().getBoundsInRoot()
            assertTrue(bounds(ROUTE_PANEL_TAG).height <= screen.height / 2 + 1.dp, "$name: the panel is at most half")
            assertStackAbovePanel()
            assertPanelTextWrapsWhole(name)
        }
    }

    /**
     * "Edge cases", large text: every text of the panel wraps between words, never inside one ("Runnin g"), no line is
     * wider than its text, no text is cut short with an ellipsis (the banners too: D21, the large-text rule wins over
     * the banner's two lines), and a type label lies inside its segment, not cut short.
     */
    private fun assertPanelTextWrapsWhole(stateName: String) {
        val texts = composeRule
            .onAllNodes(hasAnyAncestor(hasTestTag(ROUTE_PANEL_TAG)) and hasTextLayout, useUnmergedTree = true)
            .fetchSemanticsNodes()
        assertTrue(texts.isNotEmpty(), "$stateName: the panel has text")
        texts.forEach { node ->
            val text = node.config.getOrNull(SemanticsProperties.Text).orEmpty().joinToString("") { it.text }
            val layout = textLayout(node)
            val where = "$stateName, \"$text\""
            val widest = (0 until layout.lineCount).maxOf { layout.getLineRight(it) - layout.getLineLeft(it) }
            assertTrue(widest <= layout.size.width + 1f, "$where: a line of $widest px is wider than ${layout.size}")
            for (line in 0 until layout.lineCount - 1) {
                val end = layout.getLineEnd(line)
                assertTrue(
                    !(text[end - 1].isLetterOrDigit() && text[end].isLetterOrDigit()),
                    "$where breaks inside a word: \"${text.substring(0, end)}|${text.substring(end)}\""
                )
            }
            assertTrue(!layout.isLineEllipsized(layout.lineCount - 1), "$where is cut short with an ellipsis")
        }
        composeRule
            .onAllNodes(hasAnyAncestor(hasTestTag(ROUTE_TYPE_SELECTOR_TAG)) and hasTextLayout, useUnmergedTree = true)
            .fetchSemanticsNodes()
            .forEach { label ->
                val segment = assertNotNull(label.parent, "a type label lies in its segment").boundsInRoot
                val bounds = label.boundsInRoot
                assertTrue(
                    bounds.left >= segment.left && bounds.right <= segment.right,
                    "$stateName: the type label at $bounds is wider than its segment at $segment"
                )
            }
    }

    /** The text and the layout of the banner tagged [tag] in the panel. */
    private fun bannerText(tag: String): Pair<String, TextLayoutResult> {
        val node = composeRule
            .onNode(hasAnyAncestor(hasTestTag(tag)) and hasTextLayout, useUnmergedTree = true)
            .fetchSemanticsNode()
        val text = node.config.getOrNull(SemanticsProperties.Text).orEmpty().joinToString("") { it.text }
        return text to textLayout(node)
    }

    private fun assertWholeText(where: String, text: String, layout: TextLayoutResult) {
        assertTrue(!layout.isLineEllipsized(layout.lineCount - 1), "$where: \"$text\" ends in an ellipsis")
        assertTrue(!layout.multiParagraph.didExceedMaxLines, "$where: \"$text\" has more lines than the banner shows")
        assertEquals(text.length, layout.getLineEnd(layout.lineCount - 1), "$where: the banner shows all of \"$text\"")
    }

    @Test
    fun `with large text the general error banner shows its whole text`() {
        show(PLACED.copy(generationError = GenerationError.NotGenerated), fontScale = LARGE_FONT_SCALE)

        val (text, layout) = bannerText(ROUTE_ERROR_BANNER_TAG)

        assertEquals(composeRule.activity.getString(R.string.error_route_not_generated), text)
        assertTrue(layout.lineCount > 2, "at 2x the general error needs more than two lines: ${layout.lineCount}")
        assertWholeText("2x", text, layout)
    }

    @Test
    fun `at the default text size each banner text fits in two lines`() {
        show(PLACED)

        listOf(
            "no connection" to (PLACED.copy(generationError = GenerationError.NoConnection) to ROUTE_ERROR_BANNER_TAG),
            "general error" to (PLACED.copy(generationError = GenerationError.NotGenerated) to ROUTE_ERROR_BANNER_TAG),
            "permission off" to (PERMISSION_OFF to ROUTE_PERMISSION_BANNER_TAG),
            "too far" to (REPEATED_TOO_FAR to ROUTE_TOO_FAR_WARNING_TAG)
        ).forEach { (name, stateAndTag) ->
            val (state, tag) = stateAndTag
            shown = state
            composeRule.waitForIdle()

            val (text, layout) = bannerText(tag)

            assertTrue(layout.lineCount <= 2, "$name: \"$text\" takes ${layout.lineCount} lines at the default size")
            assertWholeText(name, text, layout)
        }
    }

    private fun textLayout(node: SemanticsNode): TextLayoutResult {
        val results = mutableListOf<TextLayoutResult>()
        val getLayout = assertNotNull(node.config.getOrNull(SemanticsActions.GetTextLayoutResult)?.action)
        getLayout(results)
        return results.single()
    }

    @Test
    fun `the zoom buttons move the camera`() {
        show(ROUTED)
        val moves = fakeMap.cameraMoves

        composeRule.onNodeWithContentDescription("Zoom in").performClick()
        composeRule.onNodeWithContentDescription("Zoom out").performClick()
        composeRule.waitForIdle()

        assertEquals(moves + 2, fakeMap.cameraMoves)
    }

    private companion object {
        const val PADDING_BOTTOM = 3
        const val LARGE_FONT_SCALE = 2f
        val TOUCH_TARGET = 48.dp
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val WAYPOINTS = listOf(
            RoutePoint(Coordinates(latitude = 52.521, longitude = 13.406), order = 0),
            RoutePoint(Coordinates(latitude = 52.522, longitude = 13.407), order = 1),
            RoutePoint(Coordinates(latitude = 52.523, longitude = 13.408), order = 2)
        )
        val PLACED = RouteState(startPoint = START, waypoints = WAYPOINTS, selectedActivityType = ActivityType.Running)
        val ROUTED = PLACED.copy(
            generatedRoute = Route(points = listOf(RoutePoint(START, 0)) + WAYPOINTS, distanceMeters = 500.0)
        )
        val REPEATED_TOO_FAR = ROUTED.copy(waypoints = emptyList(), repeatPosition = RepeatPosition.TooFar(START))
        val PERMISSION_OFF = RouteState(
            startPoint = START,
            selectedActivityType = ActivityType.Cycling,
            isLocationPermissionOff = true
        )
        val hasTextLayout = SemanticsMatcher.keyIsDefined(SemanticsActions.GetTextLayoutResult)

        /** Every panel state of `design/route/spec.md` and `design/repeat-route/spec.md`, with its longest texts. */
        val LARGE_TEXT_STATES = listOf(
            "route.empty-no-type" to RouteState(startPoint = START),
            "route.empty-type, permission off" to PERMISSION_OFF,
            "route.placing" to PLACED.copy(waypoints = WAYPOINTS.take(1)),
            "route.ready-no-type" to PLACED.copy(selectedActivityType = null),
            "route.ready" to PLACED,
            "route.generating" to PLACED.copy(selectedActivityType = ActivityType.Walking, isLoading = true),
            "route.routed" to ROUTED,
            "route.error-offline" to PLACED.copy(generationError = GenerationError.NotGenerated),
            "repeat.too-far" to REPEATED_TOO_FAR,
            "repeat.locating" to REPEATED_TOO_FAR.copy(repeatPosition = RepeatPosition.Locating),
            "repeat, permission off" to REPEATED_TOO_FAR.copy(repeatPosition = RepeatPosition.PermissionOff)
        )
    }
}
