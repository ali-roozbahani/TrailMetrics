package dev.roozbahani.trailmetrics.feature.route

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeRouteDraftStore
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.di.routeModule
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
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
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals

/**
 * [RouteRoot] when the directions service finds no route through the points
 * (`design/route/spec.md#route.error-offline`, roadmap step P2): the banner names the type's travel mode, the points
 * stay, and Try again and Reset work as for any other failure. The real [RouteViewModel] on fakes under Robolectric,
 * as [RouteScreenTest], kept apart so that class does not outgrow Detekt's LargeClass limit.
 */
@RunWith(RobolectricTestRunner::class)
// As RouteScreenTest: under the legacy graphics the rounded segments of the type selector reject every tap.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class RouteScreenNoRouteTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val testScheduler = TestCoroutineScheduler()
    private val directionsRepository = FakeDirectionsRepository(Result.success(GENERATED_ROUTE))
    private val robot = RouteScreenRobot(composeRule)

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
                    factory { GenerateClosedRouteUseCase(directionsRepository) }
                    single { inMemoryRouteDraftKeeper(testScheduler, FakeRouteDraftStore()) }
                    factory { noStreak() }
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

    /** The screen with [activityType] chosen, three points placed and Generate tapped. */
    private fun showGenerated(activityType: ActivityType) =
        robot.setContent()
            .selectActivityType(activityType)
            .tapMap(WP_A, WP_B, WP_C)
            .clickGenerate()

    @Test
    fun `no cycling route shows its banner with the points kept, and Try again asks again by bicycle`() {
        directionsRepository.closedRouteResult = Result.failure(RouteError.NoRouteFound(TravelMode.Bicycling))

        showGenerated(ActivityType.Cycling)
            .assertErrorBannerShown(R.string.error_no_cycling_route)
            .assertPanelNotShown()
            .assertNotLoading()
            .assertPointsAndPreviewKept(3)

        directionsRepository.closedRouteResult = Result.success(GENERATED_ROUTE)
        robot.clickTryAgain()
            .assertPanelShown()
            .assertErrorBannerNotShown()
        assertEquals(listOf(TravelMode.Bicycling, TravelMode.Bicycling), directionsRepository.travelModes)
    }

    @Test
    fun `no walking route for a run shows the walking banner, and its Reset clears the points`() {
        directionsRepository.closedRouteResult = Result.failure(RouteError.NoRouteFound(TravelMode.Walking))

        showGenerated(ActivityType.Running)
            .assertErrorBannerShown(R.string.error_no_walking_route)
            .assertPointsAndPreviewKept(3)
            .clickResetInPanel()
            .assertErrorBannerNotShown()
            .assertStartWithoutRouteShown(enabled = true)
        assertEquals(listOf(TravelMode.Walking), directionsRepository.travelModes)
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val WP_A = Coordinates(latitude = 52.521, longitude = 13.406)
        val WP_B = Coordinates(latitude = 52.522, longitude = 13.407)
        val WP_C = Coordinates(latitude = 52.523, longitude = 13.408)
        val GENERATED_ROUTE = Route(
            points = listOf(
                RoutePoint(START, 0),
                RoutePoint(WP_A, 1),
                RoutePoint(WP_B, 2),
                RoutePoint(WP_C, 3),
                RoutePoint(START, 4)
            ),
            distanceMeters = 1234.0
        )
    }
}
