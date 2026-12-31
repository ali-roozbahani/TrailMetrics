package dev.roozbahani.trailmetrics.core.designsystem.component

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals

/** `design/tracking/spec.md`, "Layout": the zoom buttons of every map that has them. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class ZoomButtonsTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val presses = mutableListOf<Float>()

    private fun show(isEnabled: Boolean) = composeRule.setContent {
        TrailMetricsTheme { ZoomButtons(isEnabled = isEnabled, onZoomBy = { presses += it }) }
    }

    private fun button(description: String) = composeRule.onNodeWithContentDescription(description)

    @Test
    fun `Zoom in is over Zoom out, each 48 and with nothing between them`() {
        show(isEnabled = true)

        val zoomIn = button("Zoom in").getBoundsInRoot()
        val zoomOut = button("Zoom out").getBoundsInRoot()
        listOf(zoomIn, zoomOut).forEach { assertEquals(48.dp to 48.dp, it.width to it.height) }
        assertEquals(zoomIn.left to zoomIn.bottom, zoomOut.left to zoomOut.top)
    }

    @Test
    fun `a press gives one level in or out`() {
        show(isEnabled = true)

        button("Zoom in").performClick()
        button("Zoom out").performClick()

        assertEquals(listOf(1f, -1f), presses)
    }

    @Test
    fun `without a map both are disabled`() {
        show(isEnabled = false)

        button("Zoom in").assertIsNotEnabled()
        button("Zoom out").assertIsNotEnabled()
    }
}
