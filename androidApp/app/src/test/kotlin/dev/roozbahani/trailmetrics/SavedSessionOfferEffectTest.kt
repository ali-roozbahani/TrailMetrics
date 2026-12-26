package dev.roozbahani.trailmetrics

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.navigation.NavDestination.Companion.hasRoute
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import dev.roozbahani.trailmetrics.core.navigation.AppRoute
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.navigation.CoordinatesNavType
import dev.roozbahani.trailmetrics.navigation.PlannedRoutePointsNavType
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.reflect.typeOf
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * [SavedSessionOfferEffect] on a real NavHost with stub destinations: the nav host's real destinations are
 * Maps screens, which this test does not need. The effect is the code that decides about the navigation.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class) // not TrailMetricsApplication: it would start the real Koin
class SavedSessionOfferEffectTest {

    @get:Rule
    val rule = createAndroidComposeRule<ComponentActivity>()

    private lateinit var navController: NavHostController
    private val offer = mutableStateOf(SavedSessionOfferState())
    private val recompositions = mutableIntStateOf(0)
    private var offersLeft = 1
    private var consumed = 0

    private fun setContent(startDestination: Any) {
        rule.setContent {
            navController = rememberNavController()
            recompositions.intValue
            TestNavHost(navController, startDestination, offer) {
                consumed++
                offersLeft--
                offer.value = offer.value.copy(offer = null)
                if (offersLeft > 0) offerSession()
            }
        }
        rule.waitForIdle()
    }

    /** As the ViewModel does for each offer. */
    private fun offerSession() {
        offer.value = SavedSessionOfferState(OFFER, offer.value.offerNumber + 1)
    }

    private fun trackingEntries(): Int =
        navController.currentBackStack.value.count { it.destination.hasRoute<AppRoute.Tracking>() }

    private fun isOnTracking(): Boolean = navController.currentDestination?.hasRoute<AppRoute.Tracking>() == true

    @Test
    fun `the offer navigates to the Tracking screen once and is consumed`() {
        setContent(AppRoute.RoutePlanning)

        offerSession()
        rule.waitForIdle()

        assertTrue(isOnTracking())
        assertEquals(1, trackingEntries())
        assertEquals(1, consumed)
        assertNull(offer.value.offer)
    }

    @Test
    fun `a recomposition after the navigation does not navigate again`() {
        setContent(AppRoute.RoutePlanning)
        offerSession()
        rule.waitForIdle()

        recompositions.intValue++
        rule.waitForIdle()

        assertEquals(1, trackingEntries())
        assertEquals(1, consumed)
    }

    @Test
    fun `the offer is consumed without navigating when the back stack is already on the Tracking screen`() {
        setContent(OFFER)

        offerSession()
        rule.waitForIdle()

        assertTrue(isOnTracking())
        assertEquals(1, trackingEntries())
        assertEquals(1, consumed)
        assertNull(offer.value.offer)
    }

    @Test
    fun `an offer present at the first composition is handled after the NavHost`() {
        offerSession()

        setContent(AppRoute.RoutePlanning)

        assertTrue(isOnTracking())
        assertEquals(1, trackingEntries())
        assertEquals(1, consumed)
    }

    // The launch's restore and the notification's Stop each offer the session, the second before the composition saw
    // that the first was consumed. Left pending, it would open a Tracking screen for a session that is long over.
    @Test
    fun `a second offer of the same session right after the first is consumed too and opens nothing`() {
        offersLeft = 2
        setContent(AppRoute.RoutePlanning)

        offerSession()
        rule.waitForIdle()

        assertEquals(1, trackingEntries())
        assertEquals(2, consumed)
        assertNull(offer.value.offer)
    }

    private companion object {
        val OFFER = AppRoute.Tracking(Coordinates(47.0, 8.0), emptyList(), ActivityType.Cycling)
    }
}

@Composable
private fun TestNavHost(
    navController: NavHostController,
    startDestination: Any,
    offer: State<SavedSessionOfferState>,
    onConsumed: () -> Unit
) {
    NavHost(navController = navController, startDestination = startDestination) {
        composable<AppRoute.RoutePlanning> { Text("route") }
        composable<AppRoute.Tracking>(
            typeMap = mapOf(
                typeOf<Coordinates>() to CoordinatesNavType,
                typeOf<List<Coordinates>>() to PlannedRoutePointsNavType,
            )
        ) { Text("tracking") }
    }
    SavedSessionOfferEffect(navController, offer.value, onConsumed)
}
