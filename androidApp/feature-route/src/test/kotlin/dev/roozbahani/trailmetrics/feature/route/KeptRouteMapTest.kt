package dev.roozbahani.trailmetrics.feature.route

import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.lifecycle.Lifecycle
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.MapColorScheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.map.LocalMapKeeper
import dev.roozbahani.trailmetrics.core.map.MapKeeper
import dev.roozbahani.trailmetrics.core.map.rememberMapKeeper
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** The Route screen comes and goes as under the navigation, which keeps its saved state; its map stays. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "w411dp-h891dp", shadows = [ShadowMapView::class])
class KeptRouteMapTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()
    private var isRouteShown by mutableStateOf(true)
    private var isAppShown by mutableStateOf(true)
    private var isDarkTheme by mutableStateOf(false)
    private var state by mutableStateOf(PLAN)
    private lateinit var keptMap: MapKeeper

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

    private fun showApp() {
        composeRule.setContent {
            if (!isAppShown) return@setContent
            keptMap = rememberMapKeeper()
            val savedStates = rememberSaveableStateHolder()
            TrailMetricsTheme(darkTheme = isDarkTheme) {
                CompositionLocalProvider(LocalInspectionMode provides false, LocalMapKeeper provides keptMap) {
                    if (isRouteShown) savedStates.SaveableStateProvider("route") { Route() }
                }
            }
        }
        composeRule.waitForIdle()
    }

    @Composable
    private fun Route() = RouteScreen(
        state = state,
        onAction = {},
        snackBarHostState = remember { SnackbarHostState() },
        showProfileSheet = false,
        onShowProfileSheetChange = {}
    )

    private fun leaveRoute() {
        isRouteShown = false
        composeRule.waitForIdle()
    }

    private fun returnToRoute() {
        isRouteShown = true
        composeRule.waitForIdle()
    }

    @Test
    fun `Route has the same map again after each visit to another tab`() {
        showApp()
        repeat(3) {
            leaveRoute()
            val away = fakeMap.views.single()
            assertFalse(away.isStarted, "a hidden map draws nothing")
            assertFalse(away.isDestroyed, "the map is gone with the screen")

            returnToRoute()
            assertTrue(fakeMap.views.single().isStarted, "the map stays stopped")
        }
        assertEquals(1, fakeMap.views.single().creations)
    }

    @Test
    fun `the camera stays where it was, and the plan is on the map once`() {
        showApp()
        val fits = fakeMap.cameraFits.size
        assertEquals(1, fits, "the restored plan is fitted")
        leaveRoute()
        fakeMap.cameraPositions.clear()

        returnToRoute()

        assertEquals(fits, fakeMap.cameraFits.size, "the plan was fitted again")
        // maps-compose gives the map the saved position; the screen gives it none of its own.
        assertEquals(1, fakeMap.cameraPositions.size, "moves: ${fakeMap.cameraPositions}")
    }

    @Test
    fun `a new current location while Route is away moves the camera on the return`() {
        state = NO_PLAN
        showApp()
        leaveRoute()
        fakeMap.cameraPositions.clear()

        state = NO_PLAN.copy(startPoint = ELSEWHERE)
        returnToRoute()

        assertEquals(LatLng(ELSEWHERE.latitude, ELSEWHERE.longitude), fakeMap.cameraPositions.last().target)
    }

    @Test
    fun `a theme change while Route is away is on the map after the return`() {
        showApp()
        assertEquals(MapColorScheme.LIGHT, fakeMap.mapColorScheme)
        leaveRoute()

        isDarkTheme = true
        returnToRoute()

        assertEquals(MapColorScheme.DARK, fakeMap.mapColorScheme)
    }

    @Test
    fun `a map that is let go while Route is away is destroyed, and the next visit gets a new one`() {
        showApp()
        leaveRoute()

        composeRule.runOnIdle { keptMap.release() }
        assertTrue(fakeMap.views.single().isDestroyed)

        returnToRoute()
        assertEquals(2, fakeMap.views.size)
        assertFalse(fakeMap.views.last().isDestroyed)
        assertEquals(2, fakeMap.cameraFits.size, "the new map does not show the whole plan")
    }

    @Test
    fun `a map that is let go while Route shows it is destroyed when Route leaves`() {
        showApp()

        composeRule.runOnIdle { keptMap.release() }
        assertFalse(fakeMap.views.single().isDestroyed, "the map on the screen was destroyed")

        leaveRoute()
        assertTrue(fakeMap.views.single().isDestroyed)
    }

    @Test
    fun `the map goes with the app's content, whether Route is shown or not`() {
        showApp()
        isAppShown = false
        composeRule.waitForIdle()
        assertTrue(fakeMap.views.single().isDestroyed, "Route was shown")

        isAppShown = true
        composeRule.waitForIdle()
        leaveRoute()
        isAppShown = false
        composeRule.waitForIdle()
        assertTrue(fakeMap.views.all { it.isDestroyed }, "Route was away")
    }

    @Test
    fun `the map goes with the Activity while Route is away`() {
        showApp()
        leaveRoute()

        composeRule.activityRule.scenario.moveToState(Lifecycle.State.DESTROYED)

        assertTrue(fakeMap.views.single().isDestroyed)
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val ELSEWHERE = Coordinates(latitude = 48.14, longitude = 11.58)
        val NO_PLAN = RouteState(startPoint = START)
        val PLAN = NO_PLAN.copy(
            waypoints = listOf(
                RoutePoint(Coordinates(latitude = 52.53, longitude = 13.40), order = 0),
                RoutePoint(Coordinates(latitude = 52.53, longitude = 13.42), order = 1)
            )
        )
    }
}
