package dev.roozbahani.trailmetrics

import android.app.Application
import android.content.res.Configuration
import android.graphics.drawable.ColorDrawable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.core.view.WindowCompat
import dev.roozbahani.trailmetrics.core.testing.FakeClock
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLogger
import dev.roozbahani.trailmetrics.core.testing.FakeRouteDraftStore
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.core.testing.repeatPositionFrom
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.route.RouteDraftKeeper
import dev.roozbahani.trailmetrics.domain.route.RouteDraftSaver
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.Logger
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.Rule
import org.junit.Test
import org.junit.rules.ExternalResource
import org.junit.runner.RunWith
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue
import dev.roozbahani.trailmetrics.feature.route.R as RouteR

/**
 * [MainActivity] with the app's own Koin modules over fakes: what its window shows before the stored theme is known,
 * and the system bars and the window background on every change after. The map is a [ShadowMapView]. The window that
 * the system draws before the Activity's first frame is not observable here.
 */
@RunWith(RobolectricTestRunner::class)
@Config(
    sdk = [35],
    qualifiers = "w411dp-h891dp",
    application = Application::class, // not TrailMetricsApplication: it would start the real Koin
    shadows = [ShadowMapView::class]
)
class MainActivityThemeTest {

    private val graph = FakeGraphRule()

    // The graph first: the compose rule launches the Activity, which asks it for its ViewModels.
    @get:Rule(order = 0)
    val graphRule: ExternalResource = graph

    @get:Rule(order = 1)
    val composeRule = createAndroidComposeRule<MainActivity>()

    private val activity get() = composeRule.activity

    private fun routeButton() = composeRule.onNodeWithText(activity.getString(RouteR.string.label_activity_type))

    /** Asks the window's pre-draw listeners, as the system does before each frame. */
    private fun isDrawHeld(): Boolean {
        var isHeld = false
        composeRule.runOnUiThread { isHeld = activity.window.decorView.viewTreeObserver.dispatchOnPreDraw() }
        return isHeld
    }

    private fun choose(mode: ThemeMode) {
        runBlocking { graph.themeModeRepository.setThemeMode(mode) }
        composeRule.waitForIdle()
    }

    private fun assertWindow(isDark: Boolean) {
        val window = activity.window
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        assertEquals(!isDark, bars.isAppearanceLightStatusBars, "dark status bar icons")
        assertEquals(!isDark, bars.isAppearanceLightNavigationBars, "dark navigation bar icons")
        val background = assertIs<ColorDrawable>(window.decorView.background)
        assertEquals(isDark, Color(background.color).luminance() < 0.5f, "a dark window background")
    }

    @Test
    fun `no frame is drawn and nothing is composed until the stored theme is known`() {
        composeRule.waitForIdle()
        assertTrue(isDrawHeld(), "the first frame was not held")
        routeButton().assertDoesNotExist()

        graph.themeModeRepository.finishFirstRead(ThemeMode.Dark)
        composeRule.waitForIdle()

        assertEquals(false, isDrawHeld(), "the frame is still held")
        routeButton().assertExists()
        assertWindow(isDark = true)
    }

    @Test
    fun `the bars and the window background follow every choice`() {
        graph.themeModeRepository.finishFirstRead(ThemeMode.System)
        composeRule.waitForIdle()
        assertWindow(isDark = false)

        choose(ThemeMode.Dark)
        assertWindow(isDark = true)

        choose(ThemeMode.Light)
        assertWindow(isDark = false)
    }

    @Test
    fun `with System the window follows the system's change, and with Light it does not`() {
        graph.themeModeRepository.finishFirstRead(ThemeMode.System)
        composeRule.waitForIdle()

        // What the system does on its theme's change: the Activity is created again with the new configuration.
        RuntimeEnvironment.setQualifiers("+night")
        composeRule.activityRule.scenario.recreate()
        composeRule.waitForIdle()
        assertWindow(isDark = true)

        choose(ThemeMode.Light)
        assertWindow(isDark = false)
    }

    @Test
    fun `a configuration change that keeps the Activity leaves the bars in the app's theme`() {
        graph.themeModeRepository.finishFirstRead(ThemeMode.Light)
        composeRule.waitForIdle()

        val night = Configuration(activity.resources.configuration).apply {
            uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or Configuration.UI_MODE_NIGHT_YES
        }
        composeRule.runOnUiThread {
            // The Activity's own configuration object, which the system updates in place before it tells the views.
            activity.resources.configuration.setTo(night)
            activity.window.decorView.dispatchConfigurationChanged(night)
        }
        composeRule.waitForIdle()

        assertWindow(isDark = false)
    }
}

/** Starts Koin with the app's modules over fakes before the Activity is launched, and stops it after. */
@OptIn(ExperimentalCoroutinesApi::class) // setMain and the test dispatchers have no stable replacement
private class FakeGraphRule : ExternalResource() {

    val themeModeRepository = FakeThemeModeRepository()

    private val scheduler = TestCoroutineScheduler()
    private val scope = CoroutineScope(SupervisorJob() + UnconfinedTestDispatcher(scheduler))
    private val locationRepository = FakeLocationRepository(Result.success(Coordinates(52.52, 13.405)))

    private val directionsRepository = object : DirectionsRepository {
        override suspend fun getClosedRoute(
            startPoint: Coordinates,
            waypoints: List<Coordinates>,
            travelMode: TravelMode
        ): Result<Route> =
            Result.failure(UnsupportedOperationException("not used"))
    }

    private val edges = module {
        single<ThemeModeRepository> { themeModeRepository }
        single<UserProfileRepository> { FakeUserProfileRepository() }
        single<Logger> { FakeLogger() }
        single { GetCurrentLocationUseCase(locationRepository) }
        single { GenerateClosedRouteUseCase(directionsRepository) }
        single { RouteDraftKeeper(RouteDraftSaver(FakeRouteDraftStore(), FakeLogger(), scope)) }
        factory { noStreak() }
        single { RepeatRouteRequests() }
        factory { repeatPositionFrom(locationRepository) }
        single {
            TrackingSessionManager(
                locationRepository = locationRepository,
                updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
                trackingServiceLauncher = FakeTrackingServiceLauncher(),
                speedCalculator = SpeedCalculator(),
                clock = FakeClock(),
                logger = FakeLogger(),
                trackingSessionStore = FakeTrackingSessionStore(),
                scope = scope
            )
        }
    }

    override fun before() {
        Dispatchers.setMain(UnconfinedTestDispatcher(scheduler))
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = FakeGoogleMap()
        startKoin { modules(trailMetricsAppModules + edges) }
    }

    override fun after() {
        stopKoin()
        scope.cancel()
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
        Dispatchers.resetMain()
    }
}
