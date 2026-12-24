package dev.roozbahani.trailmetrics.feature.route

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.lifecycle.Lifecycle
import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.di.routeModule
import dev.roozbahani.trailmetrics.feature.route.fakes.DAY_MILLIS
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.NOON_MILLIS
import dev.roozbahani.trailmetrics.feature.route.fakes.SchedulerClock
import dev.roozbahani.trailmetrics.feature.route.fakes.activityStartedAt
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
import dev.roozbahani.trailmetrics.feature.route.fakes.streakOf
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestCoroutineScheduler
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

/** The streak pill of [RouteRoot] with the real [RouteViewModel] over a saved activity: it follows the resumes. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class RouteScreenStreakTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val testScheduler = TestCoroutineScheduler()
    private val clock = SchedulerClock(testScheduler)
    private val history = FakeActivityHistoryRepository()

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher(testScheduler))
        startKoin {
            modules(
                routeModule,
                repeatRouteModule(),
                module {
                    single<UserProfileRepository> { FakeUserProfileRepository() }
                    single<ThemeModeRepository> { FakeThemeModeRepository() }
                    factory { GetCurrentLocationUseCase(FakeLocationRepository(Result.success(START))) }
                    factory {
                        GenerateClosedRouteUseCase(
                            FakeDirectionsRepository(Result.failure(RouteError.LocationUnavailable()))
                        )
                    }
                    single { inMemoryRouteDraftKeeper(testScheduler) }
                    factory { streakOf(history, clock) }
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

    @Test
    fun `the pill shows with no type chosen and is up to date after the app comes back`() {
        history.setActivities(listOf(activityStartedAt(NOON_MILLIS)))
        RouteScreenRobot(composeRule).setContent().waitForIdle().assertNoActivityTypeSelected()
        composeRule.onNodeWithText("1 active day").assertIsDisplayed()

        composeRule.activityRule.scenario.moveToState(Lifecycle.State.STARTED)
        clock.aheadMillis = 5 * DAY_MILLIS
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        composeRule.waitForIdle()

        composeRule.onNode(hasText("1 active day") and hasText("Ends tomorrow")).assertIsDisplayed()
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
    }
}
