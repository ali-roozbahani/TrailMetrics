package dev.roozbahani.trailmetrics

import android.app.Application
import android.content.pm.ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
import android.content.pm.ActivityInfo.SCREEN_ORIENTATION_USER
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.material3.Text
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import dev.roozbahani.trailmetrics.core.navigation.AppRoute
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.navigation.CoordinatesNavType
import dev.roozbahani.trailmetrics.navigation.PlannedRoutePointsNavType
import dev.roozbahani.trailmetrics.navigation.ScreenOrientationEffect
import dev.roozbahani.trailmetrics.navigation.navigateToTab
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.android.controller.ActivityController
import org.robolectric.annotation.Config
import kotlin.reflect.typeOf
import kotlin.test.assertEquals

/**
 * Which orientation each destination asks the system for, on a real NavHost with stub destinations. That
 * [TrailMetricsNavHost] asks at all is in [MainActivityOrientationTest], what the system makes of it in
 * `TrackingRotationTest` (androidTest).
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class) // not TrailMetricsApplication: it would start the real Koin
class ScreenOrientationTest {

    @get:Rule
    val rule = createEmptyComposeRule()

    private lateinit var navController: NavHostController

    /** Every request, in order: one that is taken back at once turns the screen there and back. */
    class RecordingActivity : ComponentActivity() {
        val requests = mutableListOf<Int>()

        override fun setRequestedOrientation(requestedOrientation: Int) {
            requests += requestedOrientation
            super.setRequestedOrientation(requestedOrientation)
        }
    }

    private fun show(savedState: Bundle? = null): ActivityController<RecordingActivity> {
        val controller = Robolectric.buildActivity(RecordingActivity::class.java)
        if (savedState == null) controller.setup() else controller.setup(savedState)
        controller.get().setContent {
            navController = rememberNavController()
            NavHost(navController = navController, startDestination = AppRoute.RoutePlanning) {
                composable<AppRoute.RoutePlanning> { Text("route") }
                composable<AppRoute.History> { Text("history") }
                composable<AppRoute.ActivityDetails> { Text("details") }
                composable<AppRoute.Tracking>(
                    typeMap = mapOf(
                        typeOf<Coordinates>() to CoordinatesNavType,
                        typeOf<List<Coordinates>>() to PlannedRoutePointsNavType,
                    )
                ) { Text("tracking") }
            }
            ScreenOrientationEffect(navController)
        }
        rule.waitForIdle()
        return controller
    }

    private fun ActivityController<RecordingActivity>.recreated(): ActivityController<RecordingActivity> {
        val savedState = Bundle()
        pause().stop().saveInstanceState(savedState).destroy()
        rule.waitForIdle()
        return show(savedState)
    }

    private fun navigate(move: NavHostController.() -> Unit) {
        rule.runOnUiThread { navController.move() }
        rule.waitForIdle()
    }

    @Test
    fun `only Tracking turns with the phone, and leaving it asks for portrait again`() {
        val activity = show().get()
        assertEquals(SCREEN_ORIENTATION_PORTRAIT, activity.requestedOrientation, "Route")

        navigate { navigate(TRACKING) }
        assertEquals(SCREEN_ORIENTATION_USER, activity.requestedOrientation, "Tracking")

        navigate { popBackStack() }
        assertEquals(SCREEN_ORIENTATION_PORTRAIT, activity.requestedOrientation, "Route after Tracking")
    }

    @Test
    fun `History and Details stay portrait, and Tracking opened over History goes back to a portrait History`() {
        val activity = show().get()
        navigate { navigateToTab(AppRoute.History) }
        assertEquals(SCREEN_ORIENTATION_PORTRAIT, activity.requestedOrientation, "History")
        navigate { navigate(AppRoute.ActivityDetails(1L)) }
        assertEquals(SCREEN_ORIENTATION_PORTRAIT, activity.requestedOrientation, "Details")

        navigate { navigate(TRACKING) }
        assertEquals(SCREEN_ORIENTATION_USER, activity.requestedOrientation, "Tracking")
        navigate { popBackStack() }
        assertEquals(SCREEN_ORIENTATION_PORTRAIT, activity.requestedOrientation, "Details after Tracking")
    }

    @Test
    fun `leaving Tracking asks for portrait at once, not after the transition`() {
        val activity = show().get()
        navigate { navigate(TRACKING) }

        rule.runOnUiThread {
            navController.popBackStack()
            assertEquals(SCREEN_ORIENTATION_PORTRAIT, activity.requestedOrientation)
        }
    }

    @Test
    fun `a recreated Activity on Tracking never asks for portrait`() {
        val first = show()
        navigate { navigate(TRACKING) }

        val recreated = first.recreated().get()

        assertEquals(setOf(SCREEN_ORIENTATION_USER), recreated.requests.toSet())
    }

    @Test
    fun `a recreated Activity on Route never asks to turn`() {
        val recreated = show().recreated().get()

        assertEquals(setOf(SCREEN_ORIENTATION_PORTRAIT), recreated.requests.toSet())
    }

    private companion object {
        val TRACKING = AppRoute.Tracking(Coordinates(47.0, 8.0), emptyList(), ActivityType.Cycling)
    }
}
