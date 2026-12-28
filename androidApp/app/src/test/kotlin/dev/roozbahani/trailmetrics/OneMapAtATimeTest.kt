package dev.roozbahani.trailmetrics

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.map.LocalMapKeeper
import dev.roozbahani.trailmetrics.core.map.rememberMapKeeper
import dev.roozbahani.trailmetrics.core.navigation.AppRoute
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.feature.route.RouteScreen
import dev.roozbahani.trailmetrics.feature.route.RouteState
import dev.roozbahani.trailmetrics.navigation.CoordinatesNavType
import dev.roozbahani.trailmetrics.navigation.OneMapAtATimeEffect
import dev.roozbahani.trailmetrics.navigation.PlannedRoutePointsNavType
import dev.roozbahani.trailmetrics.navigation.navigateToTab
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.reflect.typeOf
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** When Route's map lives, on a real NavHost with the real Route screen and stubs for the other destinations. */
@RunWith(RobolectricTestRunner::class)
// not TrailMetricsApplication: it would start the real Koin
@Config(sdk = [35], application = Application::class, shadows = [ShadowMapView::class])
class OneMapAtATimeTest {

    @get:Rule
    val rule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()
    private lateinit var navController: NavHostController

    @Before
    fun showApp() {
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = fakeMap
        rule.setContent {
            navController = rememberNavController()
            val keptMap = rememberMapKeeper()
            TrailMetricsTheme {
                NavHost(navController = navController, startDestination = AppRoute.RoutePlanning) {
                    composable<AppRoute.RoutePlanning> {
                        CompositionLocalProvider(LocalMapKeeper provides keptMap) {
                            RouteScreen(
                                state = RouteState(startPoint = START),
                                onAction = {},
                                snackBarHostState = remember { SnackbarHostState() },
                                showProfileSheet = false,
                                onShowProfileSheetChange = {}
                            )
                        }
                    }
                    composable<AppRoute.History> { Text("history") }
                    composable<AppRoute.ActivityDetails> { Text("details") }
                    composable<AppRoute.Tracking>(
                        typeMap = mapOf(
                            typeOf<Coordinates>() to CoordinatesNavType,
                            typeOf<List<Coordinates>>() to PlannedRoutePointsNavType,
                        )
                    ) { Text("tracking") }
                }
            }
            OneMapAtATimeEffect(navController, keptMap)
        }
        rule.waitForIdle()
    }

    @After
    fun tearDown() {
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
    }

    private fun navigate(move: NavHostController.() -> Unit) {
        rule.runOnUiThread { navController.move() }
        rule.waitForIdle()
    }

    @Test
    fun `Route keeps its map over a visit to History`() {
        navigate { navigateToTab(AppRoute.History) }
        assertFalse(fakeMap.views.single().isStarted, "the hidden map runs")

        navigate { navigateToTab(AppRoute.RoutePlanning) }

        assertTrue(fakeMap.views.single().isStarted)
    }

    @Test
    fun `Tracking and Details do not run beside Route's map`() {
        navigate { navigate(AppRoute.Tracking(START, emptyList(), ActivityType.Cycling)) }
        assertTrue(fakeMap.views.single().isDestroyed, "Tracking")

        navigate { popBackStack() }
        navigate { navigateToTab(AppRoute.History) }
        assertEquals(listOf(true, false), fakeMap.views.map { it.isDestroyed }, "History")

        navigate { navigate(AppRoute.ActivityDetails(1L)) }
        assertEquals(listOf(true, true), fakeMap.views.map { it.isDestroyed }, "Details")
    }

    @Test
    fun `a visit to History that is cut short leaves one map`() {
        rule.runOnUiThread {
            navController.navigateToTab(AppRoute.History)
            navController.navigateToTab(AppRoute.RoutePlanning)
        }
        rule.waitForIdle()

        assertEquals(1, fakeMap.views.count { !it.isDestroyed })
        assertTrue(fakeMap.views.single { !it.isDestroyed }.isStarted)
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
    }
}
