package dev.roozbahani.trailmetrics.core.designsystem.component

import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class ErrorSnackbarHostTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun `an error is shown under the corner buttons of the screen`() {
        val state = SnackbarHostState()
        composeRule.setContent {
            TrailMetricsTheme {
                ErrorSnackbarHost(state)
                LaunchedEffect(Unit) { state.showSnackbar("No route") }
            }
        }

        val message = composeRule.onNodeWithText("No route").assertIsDisplayed()
        // The buttons are 40 dp high, 16 dp from the top.
        assertTrue(message.getUnclippedBoundsInRoot().top >= 56.dp)
    }
}
