package dev.roozbahani.trailmetrics.core.designsystem.component

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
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

/** The round button of Route, History detail and Tracking. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class RoundMapButtonTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private var presses = 0

    @Test
    fun `it is 48 wide and high, inside the caller's padding`() {
        composeRule.setContent {
            TrailMetricsTheme {
                RoundMapButton(onClick = { presses++ }, modifier = Modifier.padding(16.dp)) { Text("2D") }
            }
        }

        val bounds = composeRule.onNodeWithText("2D").getBoundsInRoot()
        assertEquals(48.dp to 48.dp, bounds.width to bounds.height)
        assertEquals(16.dp to 16.dp, bounds.left to bounds.top)
    }

    @Test
    fun `a press calls onClick, and a disabled button does not`() {
        composeRule.setContent {
            TrailMetricsTheme {
                RoundMapButton(onClick = { presses++ }) { Text("on") }
                RoundMapButton(onClick = { presses += 10 }, modifier = Modifier.padding(top = 60.dp), enabled = false) {
                    Text("off")
                }
            }
        }

        composeRule.onNodeWithText("on").performClick()
        composeRule.onNodeWithText("off").assertIsNotEnabled().performClick()

        assertEquals(1, presses)
    }

    @Test
    fun `the face is on-surface unless the screen names a color`() {
        val colors = mutableMapOf<String, Color>()
        var onSurface = Color.Unspecified
        var error = Color.Unspecified
        composeRule.setContent {
            TrailMetricsTheme {
                onSurface = MaterialTheme.colorScheme.onSurface
                error = MaterialTheme.colorScheme.error
                RoundMapButton(onClick = {}) { colors["default"] = LocalContentColor.current }
                RoundMapButton(onClick = {}, contentColor = error) { colors["named"] = LocalContentColor.current }
            }
        }

        composeRule.runOnIdle { assertEquals(mapOf("default" to onSurface, "named" to error), colors) }
    }
}
