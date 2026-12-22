package dev.roozbahani.trailmetrics.feature.route

import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsNode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertHasNoClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.streak.Streak
import dev.roozbahani.trailmetrics.domain.streak.StreakDeadline
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.math.hypot
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * The streak pill on the Route screen (`design/route/spec.md`, "Streak" and "Layout"). The texts are written out here
 * because the design fixes them word for word.
 */
@RunWith(RobolectricTestRunner::class)
// Text has its real width only with the native graphics.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class StreakPillTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private fun show(streak: Streak?, fontScale: Float = 1f) {
        composeRule.setContent {
            CompositionLocalProvider(
                LocalInspectionMode provides true,
                LocalDensity provides Density(LocalDensity.current.density, fontScale)
            ) {
                TrailMetricsTheme {
                    RouteScreen(
                        state = RouteState(startPoint = START, streak = streak),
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

    /** The pill: the one node a screen reader stops at. */
    private fun pill(): SemanticsNodeInteraction = composeRule.onNode(isPill)

    /** What a screen reader reads, element by element. */
    private fun assertPillReads(vararg texts: String) {
        val config = pill().assertIsDisplayed().fetchSemanticsNode().config
        assertEquals(texts.toList(), config.getOrNull(SemanticsProperties.Text).orEmpty().map { it.text })
        assertEquals(null, config.getOrNull(SemanticsProperties.ContentDescription))
    }

    @Test
    fun `a streak that is not near its end shows the count alone`() {
        show(Streak(5, StreakDeadline.NotNear))

        assertPillReads("5 active days")
    }

    @Test
    fun `one active day is singular`() {
        show(Streak(1, StreakDeadline.NotNear))

        assertPillReads("1 active day")
    }

    @Test
    fun `the day before the last one warns in the same element`() {
        show(Streak(5, StreakDeadline.EndsTomorrow))

        assertPillReads("5 active days", "Ends tomorrow")
    }

    @Test
    fun `the last day warns in the same element`() {
        show(Streak(5, StreakDeadline.EndsToday))

        assertPillReads("5 active days", "Ends today")
    }

    @Test
    fun `no streak shows no pill`() {
        show(streak = null)

        composeRule.onAllNodes(isPill).assertCountEquals(0)
    }

    @Test
    fun `the pill cannot be tapped`() {
        show(Streak(5, StreakDeadline.EndsToday))

        pill().assertHasNoClickAction()
    }

    @Test
    fun `the pill is 48 dp high and sits 8 dp from the profile button, which keeps its place`() {
        show(Streak(5, StreakDeadline.EndsTomorrow))

        val button = composeRule.onNodeWithContentDescription("User Profile").getBoundsInRoot()
        val pill = pill().getBoundsInRoot()
        assertEquals(listOf(16.dp, 16.dp, 64.dp, 64.dp), listOf(button.left, button.top, button.right, button.bottom))
        assertEquals(8f, (pill.left - button.right).value, PIXEL)
        assertEquals(button.top.value, pill.top.value, PIXEL)
        assertEquals(48f, pill.height.value, PIXEL)
    }

    @Test
    fun `with large text the whole pill is on the screen and no text is cut`() {
        show(Streak(365, StreakDeadline.EndsTomorrow), fontScale = 2f)

        assertWholePillOnScreen()
    }

    @Test
    @Config(qualifiers = "w320dp-h640dp")
    fun `with large text on a narrow phone the pill wraps between words`() {
        show(Streak(365, StreakDeadline.EndsTomorrow), fontScale = 2f)

        assertWholePillOnScreen()
        assertTrue(textLayouts().any { (_, layout) -> layout.lineCount > 1 }, "no text wraps: the case proves nothing")
    }

    private fun assertWholePillOnScreen() {
        val screen = composeRule.onRoot().getBoundsInRoot()
        val pill = pill().getBoundsInRoot()
        assertTrue(pill.right <= screen.right - 16.dp, "the pill ends at ${pill.right} of ${screen.width}")
        val pillBounds = pill().fetchSemanticsNode().boundsInRoot
        textLayouts().forEach { (node, layout) ->
            val text = layout.layoutInput.text.text
            val bounds = node.boundsInRoot
            assertEquals(layout.size.height.toFloat(), bounds.height, PIXEL, "\"$text\" is clipped")
            assertTrue(!layout.didOverflowHeight, "\"$text\" does not fit its place")
            for (line in 0 until layout.lineCount) {
                assertLineInRoundEnds(pillBounds, bounds.topLeft, layout, line)
                val end = layout.getLineEnd(line)
                assertTrue(end == text.length || text[end - 1].isWhitespace(), "\"$text\" breaks inside a word at $end")
            }
        }
    }

    /** The pill clips what it holds to its half circles, which grow with its height: a line's corners stay in them. */
    private fun assertLineInRoundEnds(pill: Rect, text: Offset, layout: TextLayoutResult, line: Int) {
        val radius = pill.height / 2
        val baseline = text.y + layout.getLineBaseline(line)
        val capHeight = layout.layoutInput.run { with(density) { style.fontSize.toPx() } } * CAP_HEIGHT
        for (x in listOf(text.x + layout.getLineLeft(line), text.x + layout.getLineRight(line))) {
            for (y in listOf(baseline - capHeight, baseline)) {
                val centerX = x.coerceIn(pill.left + radius, pill.right - radius)
                val distance = hypot(x - centerX, y - pill.center.y)
                assertTrue(distance <= radius, "line $line: ($x, $y) is outside the pill's round end, $pill")
            }
        }
    }

    /** The pill's two texts, from the unmerged tree, where the pill itself has no text to be found by. */
    private fun textLayouts(): List<Pair<SemanticsNode, TextLayoutResult>> {
        val pillId = pill().fetchSemanticsNode().id
        val isInPill = hasAnyAncestor(SemanticsMatcher("is in the pill") { it.id == pillId })
        val nodes = composeRule.onAllNodes(isInPill and hasTextLayout, useUnmergedTree = true).fetchSemanticsNodes()
        assertEquals(2, nodes.size, "the count and the warning")
        return nodes.map { node ->
            val results = mutableListOf<TextLayoutResult>()
            assertNotNull(node.config.getOrNull(SemanticsActions.GetTextLayoutResult)?.action)(results)
            node to results.single()
        }
    }

    private companion object {
        /** A rounding of one pixel, in dp or in pixels. */
        const val PIXEL = 1f

        /** The height of a capital or a digit in Roboto, as a part of the font size. */
        const val CAP_HEIGHT = 0.71f
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val isPill = hasText("active day", substring = true)
        val hasTextLayout = SemanticsMatcher.keyIsDefined(SemanticsActions.GetTextLayoutResult)
    }
}
