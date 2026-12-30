package dev.roozbahani.trailmetrics.feature.history

import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import com.google.android.gms.maps.model.LatLng
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertFalse

/**
 * The lines the History details map draws for a saved activity: the map is rendered (no `LocalInspectionMode`) over
 * [ShadowMapView], so maps-compose adds its polylines to [FakeGoogleMap], which records them.
 */
@RunWith(RobolectricTestRunner::class)
// en-IE: the metric texts do not depend on the machine's locale (plan D9).
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp", shadows = [ShadowMapView::class])
class DetailsScreenMapTest {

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

    @Test
    fun `an activity with two segments draws two lines and none between them`() {
        show(activity(path = BEFORE_PAUSE + AFTER_PAUSE, starts = listOf(BEFORE_PAUSE.size)))

        assertEquals(listOf(BEFORE_PAUSE.asLatLngs(), AFTER_PAUSE.asLatLngs()), fakeMap.polylinePoints)
        val chord = listOf(BEFORE_PAUSE.last(), AFTER_PAUSE.first()).asLatLngs()
        fakeMap.polylinePoints.forEach { line ->
            assertFalse(line.windowed(2).contains(chord), "a line joins the two segments: $line")
        }
    }

    @Test
    fun `an activity stored without segment starts draws one line`() {
        show(activity(path = BEFORE_PAUSE + AFTER_PAUSE, starts = emptyList()))

        assertEquals(listOf((BEFORE_PAUSE + AFTER_PAUSE).asLatLngs()), fakeMap.polylinePoints)
    }

    @Test
    fun `a one-point segment draws nothing`() {
        show(activity(path = BEFORE_PAUSE + AFTER_PAUSE.take(1), starts = listOf(BEFORE_PAUSE.size)))

        assertEquals(listOf(BEFORE_PAUSE.asLatLngs()), fakeMap.polylinePoints)
    }

    @Test
    fun `a planned route is drawn under the recorded lines`() {
        show(activity(path = BEFORE_PAUSE, starts = emptyList(), planned = PLANNED))

        assertEquals(listOf(PLANNED.asLatLngs(), BEFORE_PAUSE.asLatLngs()), fakeMap.polylinePoints)
    }

    @Test
    @Config(qualifiers = "xhdpi")
    fun `the planned route and the recorded lines are 8 dp wide`() {
        show(activity(path = BEFORE_PAUSE + AFTER_PAUSE, starts = listOf(BEFORE_PAUSE.size), planned = PLANNED))

        assertEquals(List(size = 3) { 16f }, fakeMap.polylines.map { it.width }, "in pixels, 2 for a dp")
    }

    @Test
    fun `the recorded line is on the planned route where it was near it, and the camera fits the recorded path`() {
        val besideRoute = listOf(Coordinates(52.0, 13.0), Coordinates(52.001, 13.00015), Coordinates(52.002, 13.01))
        show(activity(path = besideRoute, starts = emptyList(), planned = PLANNED))

        val line = fakeMap.polylinePoints.last()
        // 10 m beside the route, and then far away from it.
        assertEquals(LatLng(52.001, 13.0).latitude, line[1].latitude, 1e-5)
        assertEquals(LatLng(52.001, 13.0).longitude, line[1].longitude, 1e-5)
        assertEquals(LatLng(52.002, 13.01), line.last())
        val bounds = fakeMap.cameraFits.last().bounds
        assertEquals(LatLng(52.0, 13.0) to LatLng(52.02, 13.01), bounds.southwest to bounds.northeast)
    }

    private fun show(activity: ActivityRecord) {
        composeRule.setContent {
            TrailMetricsTheme {
                CompositionLocalProvider(LocalInspectionMode provides false) {
                    DetailsScreen(
                        state = DetailsState(activity = activity, isLoading = false),
                        onAction = {},
                        onNavigateBack = {},
                        snackBarHostState = remember { SnackbarHostState() }
                    )
                }
            }
        }
        composeRule.waitForIdle()
    }

    private fun activity(path: List<Coordinates>, starts: List<Int>, planned: List<Coordinates> = emptyList()) =
        ActivityRecord(
            id = 1,
            activityType = ActivityType.Running,
            startedAtEpochMillis = 1_000L,
            endedAtEpochMillis = 61_000L,
            distanceMeters = 250.0,
            durationMillis = 60_000L,
            averageSpeedMetersPerSecond = 4.2f,
            calories = 18.0,
            plannedRoutePoints = planned,
            actualPath = path,
            snapshotFilePath = null,
            actualPathSegmentStarts = starts
        )

    private fun List<Coordinates>.asLatLngs() = map { LatLng(it.latitude, it.longitude) }

    private companion object {
        val PLANNED = listOf(Coordinates(52.0, 13.0), Coordinates(52.02, 13.0))
        val BEFORE_PAUSE = listOf(Coordinates(52.0, 13.0), Coordinates(52.001, 13.0), Coordinates(52.002, 13.0))
        val AFTER_PAUSE = listOf(Coordinates(52.01, 13.01), Coordinates(52.011, 13.01))
    }
}
