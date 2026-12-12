package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Before
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** The theme choice in [RouteViewModel]'s state, and the profile sheet's Save with a weight, a theme or both. */
class RouteViewModelThemeModeTest {

    private val testScheduler = TestCoroutineScheduler()
    private val userProfileRepository = FakeUserProfileRepository(PROFILE)
    private val themeModeRepository = FakeThemeModeRepository()

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher(testScheduler))
    }

    @OptIn(ExperimentalCoroutinesApi::class) // resetMain has no stable replacement
    @After
    fun tearDown() {
        Dispatchers.resetMain()
    }

    private fun createViewModel() = RouteViewModel(
        getCurrentLocationUseCase = GetCurrentLocationUseCase(FakeLocationRepository(Result.success(START))),
        generateClosedRouteUseCase = GenerateClosedRouteUseCase(
            FakeDirectionsRepository(Result.failure(RouteError.LocationUnavailable()))
        ),
        userProfileRepository = userProfileRepository,
        themeModeRepository = themeModeRepository,
        routeDraftKeeper = inMemoryRouteDraftKeeper(testScheduler)
    ).also { testScheduler.runCurrent() }

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.collectEvents(viewModel: RouteViewModel): List<RouteEvent> {
        val events = mutableListOf<RouteEvent>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }
        return events
    }

    private fun RouteViewModel.save(weightKg: Double?, themeMode: ThemeMode?) {
        onAction(RouteAction.UserProfileSaved(weightKg, themeMode))
        testScheduler.runCurrent()
    }

    @Test
    fun `the state has no theme until the first read and then the saved one`() = runTest(testScheduler) {
        val viewModel = createViewModel()
        assertNull(viewModel.state.value.themeMode)

        themeModeRepository.finishFirstRead(ThemeMode.Dark)
        testScheduler.runCurrent()

        assertEquals(ThemeMode.Dark, viewModel.state.value.themeMode)
    }

    @Test
    fun `Reset clears the plan and keeps the saved theme`() = runTest(testScheduler) {
        themeModeRepository.finishFirstRead(ThemeMode.Light)
        val viewModel = createViewModel()
        viewModel.onAction(RouteAction.MapTapped(START))

        viewModel.onAction(RouteAction.ResetClicked)
        testScheduler.runCurrent()

        assertEquals(emptyList(), viewModel.state.value.waypoints)
        assertEquals(ThemeMode.Light, viewModel.state.value.themeMode)
    }

    @Test
    fun `saving both values stores both and shows both in the state`() = runTest(testScheduler) {
        val viewModel = createViewModel()

        viewModel.save(weightKg = 72.5, themeMode = ThemeMode.Dark)

        assertEquals(listOf(UserProfile(72.5)), userProfileRepository.savedProfiles)
        assertEquals(listOf(ThemeMode.Dark), themeModeRepository.savedModes)
        assertEquals(UserProfile(72.5), viewModel.state.value.userProfile)
        assertEquals(ThemeMode.Dark, viewModel.state.value.themeMode)
    }

    @Test
    fun `saving the theme alone leaves the stored profile`() = runTest(testScheduler) {
        val viewModel = createViewModel()

        viewModel.save(weightKg = null, themeMode = ThemeMode.Light)

        assertEquals(listOf(ThemeMode.Light), themeModeRepository.savedModes)
        assertEquals(emptyList(), userProfileRepository.savedProfiles)
        assertEquals(PROFILE, viewModel.state.value.userProfile)
    }

    @Test
    fun `saving the weight alone writes no theme`() = runTest(testScheduler) {
        val viewModel = createViewModel()

        viewModel.save(weightKg = 72.5, themeMode = null)

        assertEquals(emptyList(), themeModeRepository.savedModes)
    }

    @Test
    fun `a failed theme write shows one error and leaves the theme, and the weight is saved`() =
        runTest(testScheduler) {
            themeModeRepository.finishFirstRead(ThemeMode.Light)
            themeModeRepository.setThemeModeFailure = IllegalStateException("disk full")
            val viewModel = createViewModel()
            val events = collectEvents(viewModel)

            viewModel.save(weightKg = 72.5, themeMode = ThemeMode.Dark)

            assertEquals(listOf<RouteEvent>(RouteEvent.ShowError(RouteUiError.General)), events)
            assertEquals(ThemeMode.Light, viewModel.state.value.themeMode)
            assertEquals(UserProfile(72.5), viewModel.state.value.userProfile)
        }

    @Test
    fun `a failed weight write shows one error and leaves the theme too`() = runTest(testScheduler) {
        themeModeRepository.finishFirstRead(ThemeMode.Light)
        userProfileRepository.saveUserProfileFailure = IllegalStateException("disk full")
        val viewModel = createViewModel()
        val events = collectEvents(viewModel)

        viewModel.save(weightKg = 72.5, themeMode = ThemeMode.Dark)

        assertEquals(listOf<RouteEvent>(RouteEvent.ShowError(RouteUiError.General)), events)
        assertEquals(emptyList(), themeModeRepository.savedModes)
        assertEquals(ThemeMode.Light, viewModel.state.value.themeMode)
        assertEquals(PROFILE, viewModel.state.value.userProfile)
    }

    @Test
    fun `a cancelled theme write shows no error`() = runTest(testScheduler) {
        themeModeRepository.setThemeModeFailure = CancellationException("cancelled")
        val viewModel = createViewModel()
        val events = collectEvents(viewModel)

        viewModel.save(weightKg = null, themeMode = ThemeMode.Dark)

        assertEquals(emptyList(), events)
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val PROFILE = UserProfile(weightKg = 70.0)
    }
}
