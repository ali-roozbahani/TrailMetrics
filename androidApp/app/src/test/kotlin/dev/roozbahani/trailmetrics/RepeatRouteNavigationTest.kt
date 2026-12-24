package dev.roozbahani.trailmetrics

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.assertIsNotEnabled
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
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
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

/**
 * Repeat route across the tabs (`design/history/spec.md`, "Repeat route"): Detail opens the Route tab with the
 * activity's line and stays open in the History tab. The app's own [TrailMetricsNavHost] with the real screens on
 * fakes; the map is not rendered (no Maps SDK on the JVM).
 */
@RunWith(RobolectricTestRunner::class)
// not TrailMetricsApplication: it would start the real Koin
// en-IE: an English metric locale, so the distance is in kilometers
@Config(sdk = [35], application = Application::class, qualifiers = "en-rIE-w411dp-h891dp")
class RepeatRouteNavigationTest {

    @get:Rule
    val rule = createAndroidComposeRule<ComponentActivity>()

    private val scheduler = TestCoroutineScheduler()
    private val history = FakeActivityHistoryRepository().apply { setActivities(listOf(RUN)) }

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    @Before
    fun setUp() {
        val dispatcher = UnconfinedTestDispatcher(scheduler)
        Dispatchers.setMain(dispatcher)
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
                    factory { GetCurrentLocationUseCase(FakeLocationRepository(Result.success(LINE.first()))) }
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

    private fun repeatButton() = rule.onNodeWithText("Repeat route")

    private fun openDetailAndRepeat() {
        rule.setContent {
            TrailMetricsTheme {
                CompositionLocalProvider(LocalInspectionMode provides true) {
                    TrailMetricsNavHost(stopTrackingRequested = remember { mutableStateOf(false) })
                }
            }
        }
        tab(R.string.tab_history).performClick()
        rule.onNode(hasText(RUN_DISTANCE, substring = true)).performClick()
        repeatButton().performClick()
        rule.waitForIdle()
    }

    private fun assertRepeatedRouteShown() {
        tab(R.string.tab_route).assertIsSelected()
        rule.onNodeWithText("Finding your location…").assertExists()
        rule.onNodeWithText("Reset").assertExists()
        rule.onNodeWithText("Start").assertIsNotEnabled()
        repeatButton().assertDoesNotExist()
    }

    @Test
    fun `Repeat route opens the Route tab with the line`() {
        openDetailAndRepeat()

        assertRepeatedRouteShown()
    }

    @Test
    fun `Detail is still open in the History tab, and repeats the route again`() {
        openDetailAndRepeat()

        tab(R.string.tab_history).performClick()
        rule.waitForIdle()
        repeatButton().assertExists().performClick()
        rule.waitForIdle()

        assertRepeatedRouteShown()
    }

    /** A repeated route asks for no directions. */
    private object NoDirections : DirectionsRepository {
        override suspend fun getClosedRoute(
            startPoint: Coordinates,
            waypoints: List<Coordinates>,
            travelMode: TravelMode
        ): Result<Route> = error("no route is generated in this test")
    }

    private companion object {
        const val RUN_DISTANCE = "5.23"
        val LINE = listOf(Coordinates(52.52, 13.40), Coordinates(52.53, 13.40), Coordinates(52.53, 13.42))
        val RUN = ActivityRecord(
            id = 1L,
            activityType = ActivityType.Running,
            startedAtEpochMillis = 1_758_000_000_000L,
            endedAtEpochMillis = 1_758_001_800_000L,
            distanceMeters = 5_230.0,
            durationMillis = 1_800_000L,
            averageSpeedMetersPerSecond = 2.9f,
            calories = 412.0,
            plannedRoutePoints = LINE,
            actualPath = LINE,
            snapshotFilePath = null
        )
    }
}
