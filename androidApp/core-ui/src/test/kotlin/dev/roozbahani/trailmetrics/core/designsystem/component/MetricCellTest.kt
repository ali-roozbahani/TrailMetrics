package dev.roozbahani.trailmetrics.core.designsystem.component

import androidx.activity.ComponentActivity
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // Text has its real size only with it.
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class MetricCellTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private fun show(fontScale: Float = 1f) = composeRule.setContent {
        CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale)) {
            TrailMetricsTheme(darkTheme = false) {
                MetricCell(label = "Distance", value = "3.42 km", icon = ICON)
            }
        }
    }

    private fun boundsOf(text: String) =
        composeRule.onNodeWithText(text, useUnmergedTree = true).getBoundsInRoot()

    private fun styleOf(text: String): TextStyle {
        val layouts = mutableListOf<TextLayoutResult>()
        val node = composeRule.onNodeWithText(text, useUnmergedTree = true).fetchSemanticsNode()
        composeRule.runOnUiThread { node.config[SemanticsActions.GetTextLayoutResult].action?.invoke(layouts) }
        return layouts.single().layoutInput.style
    }

    @Test
    fun `the value in 18 medium stands above the label in 11`() {
        show()

        assertTrue(boundsOf("3.42 km").bottom <= boundsOf("Distance").top)
        assertEquals(18.sp to FontWeight.Medium, styleOf("3.42 km").let { it.fontSize to it.fontWeight })
        assertEquals(11.sp, styleOf("Distance").fontSize)
    }

    @Test
    fun `a screen reader gets the value and its label as one element`() {
        show()

        composeRule.onNode(hasText("3.42 km") and hasText("Distance")).assertExists()
    }

    @Test
    fun `at the largest text size the value still stands above the label`() {
        show(fontScale = 2f)

        assertTrue(boundsOf("3.42 km").bottom <= boundsOf("Distance").top)
    }

    private companion object {
        val ICON = ImageVector.Builder(
            defaultWidth = 24.dp,
            defaultHeight = 24.dp,
            viewportWidth = 24f,
            viewportHeight = 24f
        ).build()
    }
}
