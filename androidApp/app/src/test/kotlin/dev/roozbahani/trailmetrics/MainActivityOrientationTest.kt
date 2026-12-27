package dev.roozbahani.trailmetrics

import android.app.Application
import android.content.pm.ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
import android.content.pm.ActivityInfo.SCREEN_ORIENTATION_USER
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ActivityScenario
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import org.junit.Rule
import org.junit.Test
import org.junit.rules.ExternalResource
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals

/**
 * The orientation [MainActivity] asks for on its real screens; the rule for each destination is in
 * [ScreenOrientationTest].
 */
@RunWith(RobolectricTestRunner::class)
@Config(
    sdk = [35],
    qualifiers = "w411dp-h891dp",
    application = Application::class, // not TrailMetricsApplication: it would start the real Koin
    shadows = [ShadowMapView::class]
)
class MainActivityOrientationTest {

    private val graph = FakeGraphRule()

    @get:Rule(order = 0)
    val graphRule: ExternalResource = graph

    @get:Rule(order = 1)
    val composeRule = createEmptyComposeRule()

    private fun launch(steps: (ActivityScenario<MainActivity>) -> Unit) {
        graph.themeModeRepository.finishFirstRead(ThemeMode.Light)
        ActivityScenario.launch(MainActivity::class.java).use {
            composeRule.waitForIdle()
            steps(it)
        }
    }

    private fun ActivityScenario<MainActivity>.assertRequested(expected: Int, screen: String) =
        onActivity { assertEquals(expected, it.requestedOrientation, screen) }

    @Test
    fun `the Activity starts in portrait however the phone is held`() {
        assertEquals("portrait", MergedManifest.mainActivityAttribute("screenOrientation"))
    }

    @Test
    fun `Route is portrait`() = launch { it.assertRequested(SCREEN_ORIENTATION_PORTRAIT, "Route") }

    @Test
    fun `an offered session turns with the phone, also after a recreation, and Back brings a portrait Route`() {
        graph.trackingSessionStore.stored = TrackingState.Finished(METRICS)
        graph.trackingSessionStore.storedActivityType = ActivityType.Running

        launch { scenario ->
            scenario.assertRequested(SCREEN_ORIENTATION_USER, "Tracking")

            scenario.recreate()
            composeRule.waitForIdle()
            scenario.assertRequested(SCREEN_ORIENTATION_USER, "Tracking after a recreation")

            composeRule.onNodeWithContentDescription("Back").performClick()
            composeRule.waitForIdle()
            scenario.assertRequested(SCREEN_ORIENTATION_PORTRAIT, "Route after Tracking")
        }
    }

    private companion object {
        val METRICS = TrackingMetrics(
            elapsedMillis = 30_000L,
            lastUpdateElapsedRealtimeMillis = 30_000L,
            distanceMeters = 111.0,
            path = listOf(Coordinates(52.000, 13.000), Coordinates(52.001, 13.000))
        )
    }
}
