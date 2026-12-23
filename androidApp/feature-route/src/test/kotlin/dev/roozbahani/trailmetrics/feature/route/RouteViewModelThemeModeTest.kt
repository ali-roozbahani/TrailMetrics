package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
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

/** The theme choice in [RouteViewModel]: what a selected theme stores, shows and leaves when it cannot be stored. */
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
        planSources = planSourcesOf(inMemoryRouteDraftKeeper(testScheduler)),
        observeStreakUseCase = noStreak()
    ).also { testScheduler.runCurrent() }

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private fun TestScope.collectEvents(viewModel: RouteViewModel): List<RouteEvent> {
        val events = mutableListOf<RouteEvent>()
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { viewModel.events.toList(events) }
        return events
    }

    private fun RouteViewModel.act(action: RouteAction) {
        onAction(action)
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
    fun `a selected theme is stored and shown without the profile`() = runTest(testScheduler) {
        val viewModel = createViewModel()

        viewModel.act(RouteAction.ThemeModeSelected(ThemeMode.Dark))

        assertEquals(listOf(ThemeMode.Dark), themeModeRepository.savedModes)
        assertEquals(ThemeMode.Dark, viewModel.state.value.themeMode)
        assertEquals(emptyList(), userProfileRepository.savedProfiles)
        assertEquals(PROFILE, viewModel.state.value.userProfile)
    }

    @Test
    fun `a selected theme is not shown before it is stored`() = runTest(testScheduler) {
        themeModeRepository.finishFirstRead(ThemeMode.Light)
        val gate = CompletableDeferred<Unit>()
        themeModeRepository.setThemeModeGate = gate
        val viewModel = createViewModel()

        viewModel.act(RouteAction.ThemeModeSelected(ThemeMode.Dark))
        assertEquals(ThemeMode.Light, viewModel.state.value.themeMode)

        gate.complete(Unit)
        testScheduler.runCurrent()
        assertEquals(ThemeMode.Dark, viewModel.state.value.themeMode)
    }

    @Test
    fun `saving the weight writes no theme`() = runTest(testScheduler) {
        val viewModel = createViewModel()

        viewModel.act(RouteAction.UserProfileSaved(72.5))

        assertEquals(listOf(UserProfile(72.5)), userProfileRepository.savedProfiles)
        assertEquals(emptyList(), themeModeRepository.savedModes)
    }

    @Test
    fun `two themes selected while the first is being stored end with the later one`() = runTest(testScheduler) {
        val gate = CompletableDeferred<Unit>()
        themeModeRepository.setThemeModeGate = gate
        val viewModel = createViewModel()

        viewModel.act(RouteAction.ThemeModeSelected(ThemeMode.Light))
        viewModel.act(RouteAction.ThemeModeSelected(ThemeMode.Dark))
        gate.complete(Unit)
        testScheduler.runCurrent()

        assertEquals(listOf(ThemeMode.Light, ThemeMode.Dark), themeModeRepository.savedModes)
        assertEquals(ThemeMode.Dark, viewModel.state.value.themeMode)
    }

    @Test
    fun `a failed theme write keeps the theme and is an error in the state, not an event`() = runTest(testScheduler) {
        themeModeRepository.finishFirstRead(ThemeMode.Light)
        themeModeRepository.setThemeModeFailure = IllegalStateException("disk full")
        val viewModel = createViewModel()
        val events = collectEvents(viewModel)

        viewModel.act(RouteAction.ThemeModeSelected(ThemeMode.Dark))

        assertEquals(RouteUiError.General, viewModel.state.value.themeModeError)
        assertEquals(ThemeMode.Light, viewModel.state.value.themeMode)
        assertEquals(emptyList(), events)
    }

    @Test
    fun `the next choice clears the error before it is stored`() = runTest(testScheduler) {
        themeModeRepository.setThemeModeFailure = IllegalStateException("disk full")
        val viewModel = createViewModel()
        viewModel.act(RouteAction.ThemeModeSelected(ThemeMode.Dark))
        themeModeRepository.setThemeModeFailure = null
        themeModeRepository.setThemeModeGate = CompletableDeferred()

        viewModel.act(RouteAction.ThemeModeSelected(ThemeMode.Dark))

        assertNull(viewModel.state.value.themeModeError)
    }

    @Test
    fun `a write that fails after the next choice was made leaves no error once that one is stored`() =
        runTest(testScheduler) {
            val gate = CompletableDeferred<Unit>()
            themeModeRepository.setThemeModeGate = gate
            val viewModel = createViewModel()
            themeModeRepository.setThemeModeFailure = IllegalStateException("disk full")
            viewModel.act(RouteAction.ThemeModeSelected(ThemeMode.Light))
            themeModeRepository.setThemeModeFailure = null
            viewModel.act(RouteAction.ThemeModeSelected(ThemeMode.Dark))

            gate.complete(Unit)
            testScheduler.runCurrent()

            assertNull(viewModel.state.value.themeModeError)
            assertEquals(ThemeMode.Dark, viewModel.state.value.themeMode)
        }

    @Test
    fun `closing the profile sheet clears the error`() = runTest(testScheduler) {
        themeModeRepository.setThemeModeFailure = IllegalStateException("disk full")
        val viewModel = createViewModel()
        viewModel.act(RouteAction.ThemeModeSelected(ThemeMode.Dark))

        viewModel.act(RouteAction.ProfileSheetClosed)

        assertNull(viewModel.state.value.themeModeError)
    }

    @Test
    fun `a failed weight write shows one error and leaves the profile and the theme`() = runTest(testScheduler) {
        themeModeRepository.finishFirstRead(ThemeMode.Light)
        userProfileRepository.saveUserProfileFailure = IllegalStateException("disk full")
        val viewModel = createViewModel()
        val events = collectEvents(viewModel)

        viewModel.act(RouteAction.UserProfileSaved(72.5))

        assertEquals(listOf<RouteEvent>(RouteEvent.ShowError(RouteUiError.General)), events)
        assertNull(viewModel.state.value.themeModeError)
        assertEquals(ThemeMode.Light, viewModel.state.value.themeMode)
        assertEquals(PROFILE, viewModel.state.value.userProfile)
    }

    @Test
    fun `a cancelled theme write shows no error`() = runTest(testScheduler) {
        themeModeRepository.setThemeModeFailure = CancellationException("cancelled")
        val viewModel = createViewModel()
        val events = collectEvents(viewModel)

        viewModel.act(RouteAction.ThemeModeSelected(ThemeMode.Dark))

        assertNull(viewModel.state.value.themeModeError)
        assertEquals(emptyList(), events)
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val PROFILE = UserProfile(weightKg = 70.0)
    }
}
