package dev.roozbahani.trailmetrics.feature.history

import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.toSummary
import dev.roozbahani.trailmetrics.feature.history.fakes.activityRecord
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.util.Locale
import java.util.TimeZone
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** The History card at the default text size and at font scale 2 (`design/history/spec.md`, "Large text"). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // Texts have their real widths only with the native graphics.
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp")
class HistoryScreenLargeTextTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private fun show(state: HistoryState, fontScale: Float) {
        composeRule.setContent {
            CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale)) {
                TrailMetricsTheme {
                    HistoryScreen(
                        state = state,
                        onAction = {},
                        snackBarHostState = remember { SnackbarHostState() }
                    )
                }
            }
        }
        composeRule.waitForIdle()
    }

    private fun bounds(text: String) = composeRule.onNodeWithText(text, useUnmergedTree = true).getBoundsInRoot()

    private val dateText: String
        get() = ActivityDateTexts(Locale.forLanguageTag("en-IE"), TimeZone.getDefault(), composeRule.activity.resources)
            .dayAndTime(RIDE.startedAtEpochMillis)

    private fun cardHeight() = composeRule.onNode(hasText("Cycling") and hasClickAction()).getBoundsInRoot().height

    @Test
    fun `at the default size the card is 200 dp with the date next to the type and three columns`() {
        show(HistoryState(listOf(RIDE)), fontScale = 1f)

        assertEquals(200.dp, cardHeight())
        assertEquals(bounds("Cycling").top, bounds(dateText).top)
        assertEquals(bounds("21.40 km").top, bounds("1:04:51").top)
        assertEquals(bounds("21.40 km").top, bounds("655 kcal").top)
        composeRule.assertTextsAreWhole(hasAnyAncestor(isRoot()))
    }

    @Test
    fun `at font scale 2 the card grows, the date is under the type, the values wrap and no text is cut`() {
        show(HistoryState(listOf(RIDE)), fontScale = 2f)

        assertTrue(cardHeight() > 200.dp, "the card grows: ${cardHeight()}")
        assertTrue(bounds(dateText).top >= bounds("Cycling").bottom, "the date is under the type")
        assertTrue(bounds("655 kcal").top >= bounds("21.40 km").bottom, "the values wrap")
        assertTrue(bounds("Distance").top >= bounds(dateText).bottom, "the values are under the date")
        composeRule.assertTextsAreWhole(hasAnyAncestor(isRoot()))
    }

    @Test
    fun `at font scale 2 the empty state shows its texts whole`() {
        show(HistoryState(), fontScale = 2f)

        composeRule.assertTextsAreWhole(hasAnyAncestor(isRoot()))
    }

    private companion object {
        val RIDE = activityRecord(id = 1L).copy(
            activityType = ActivityType.Cycling,
            distanceMeters = 21_400.0,
            durationMillis = 3_891_000L,
            calories = 655.0
        ).toSummary()
    }
}
