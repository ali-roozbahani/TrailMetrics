package dev.roozbahani.trailmetrics

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLogger
import dev.roozbahani.trailmetrics.core.testing.FakeRouteDraftStore
import dev.roozbahani.trailmetrics.core.testing.FakeSnapshotFileDeleter
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.core.testing.repeatPositionFrom
import dev.roozbahani.trailmetrics.core.testing.repeatRouteInto
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.route.RouteDraftKeeper
import dev.roozbahani.trailmetrics.domain.route.RouteDraftSaver
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveActivitiesUseCase
import dev.roozbahani.trailmetrics.domain.util.SnapshotFileDeleter
import dev.roozbahani.trailmetrics.feature.history.di.historyUiModule
import dev.roozbahani.trailmetrics.feature.route.di.routeModule
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import dev.roozbahani.trailmetrics.feature.history.R as HistoryR
import dev.roozbahani.trailmetrics.feature.route.R as RouteR

/**
 * `design/history/spec.md#history.empty`: "Go to Route" opens the Route tab, in the app's own [TrailMetricsNavHost]
 * with the real Route and History screens on fakes. The map is not rendered (no Maps SDK on the JVM).
 */
@RunWith(RobolectricTestRunner::class)
// not TrailMetricsApplication: it would start the real Koin
@Config(sdk = [35], application = Application::class, qualifiers = "w411dp-h891dp")
class HistoryGoToRouteTest {

    @get:Rule
    val rule = createAndroidComposeRule<ComponentActivity>()

    private val scheduler = TestCoroutineScheduler()

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    @Before
    fun setUp() {
        val dispatcher = UnconfinedTestDispatcher(scheduler)
        Dispatchers.setMain(dispatcher)
        val history = FakeActivityHistoryRepository().apply { setActivities(emptyList()) }
        startKoin {
            modules(
                routeModule,
                historyUiModule,
                module {
                    single<ActivityHistoryRepository> { history }
                    factory { ObserveActivitiesUseCase(activityHistoryRepository = get()) }
                    single<SnapshotFileDeleter> { FakeSnapshotFileDeleter(deleteFromDisk = false) }
                    single<UserProfileRepository> { FakeUserProfileRepository() }
                    single<ThemeModeRepository> { FakeThemeModeRepository() }
                    factory { GetCurrentLocationUseCase(FakeLocationRepository(Result.success(START))) }
                    factory { GenerateClosedRouteUseCase(NoDirections) }
                    single {
                        RouteDraftKeeper(RouteDraftSaver(FakeRouteDraftStore(), FakeLogger(), TestScope(dispatcher)))
                    }
                    factory { noStreak() }
                    single { RepeatRouteRequests() }
                    factory { repeatPositionFrom() }
                    factory { repeatRouteInto(requests = get()) }
                }
            )
        }
    }

    @OptIn(ExperimentalCoroutinesApi::class) // resetMain has no stable replacement
    @After
    fun tearDown() {
        stopKoin()
        Dispatchers.resetMain()
    }

    private fun tab(name: Int) = rule.onNode(hasText(rule.activity.getString(name)) and isSelectable())

    @Test
    fun `Go to Route in an empty History opens the Route tab, and History opens again from the bar`() {
        rule.setContent {
            TrailMetricsTheme {
                CompositionLocalProvider(LocalInspectionMode provides true) {
                    TrailMetricsNavHost(stopTrackingRequested = remember { mutableStateOf(false) })
                }
            }
        }
        val goToRoute = rule.activity.getString(HistoryR.string.btn_go_to_route)
        tab(R.string.tab_history).performClick()
        rule.onNodeWithText(goToRoute).assertExists()

        rule.onNodeWithText(goToRoute).performClick()

        rule.onNodeWithText(rule.activity.getString(RouteR.string.label_activity_type)).assertExists()
        rule.onNodeWithText(goToRoute).assertDoesNotExist()
        tab(R.string.tab_route).assertIsSelected()
        tab(R.string.tab_history).assertIsNotSelected().performClick()
        rule.onNodeWithText(goToRoute).assertExists()
    }

    /** No route is generated here. */
    private object NoDirections : DirectionsRepository {
        override suspend fun getClosedRoute(
            startPoint: Coordinates,
            waypoints: List<Coordinates>,
            travelMode: TravelMode
        ): Result<Route> = error("no route is generated in this test")
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
    }
}
