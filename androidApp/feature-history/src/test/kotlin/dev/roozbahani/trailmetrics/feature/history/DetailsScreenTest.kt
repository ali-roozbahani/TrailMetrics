package dev.roozbahani.trailmetrics.feature.history

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.lifecycle.Lifecycle
import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeSnapshotFileDeleter
import dev.roozbahani.trailmetrics.core.testing.repeatRouteInto
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.usecase.ObserveActivitiesUseCase
import dev.roozbahani.trailmetrics.domain.util.SnapshotFileDeleter
import dev.roozbahani.trailmetrics.feature.history.di.historyUiModule
import dev.roozbahani.trailmetrics.feature.history.fakes.activityRecord
import kotlinx.coroutines.CompletableDeferred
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
import kotlin.test.assertEquals

/**
 * [DetailsRoot] with the real [DetailsViewModel] from [historyUiModule], on a fake repository,
 * under Robolectric. Navigation lives in `androidApp/app`, so "navigated back" is a call of
 * the `onNavigateBack` callback.
 */
@RunWith(RobolectricTestRunner::class)
// en-IE, an English metric locale with "." as the decimal separator, so the metric texts do not depend on the
// machine's locale (plan D9).
@Config(sdk = [35], qualifiers = "en-rIE")
class DetailsScreenTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val testScheduler = TestCoroutineScheduler()
    private val activityHistoryRepository = FakeActivityHistoryRepository()
    private val robot = DetailsScreenRobot(composeRule)
    private val requests = RepeatRouteRequests()
    private var navigateBackCalls = 0

    /** At each opening of the Route tab, whether the route was already there for it. */
    private val openRouteCalls = mutableListOf<Boolean>()

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher(testScheduler))
        startKoin {
            modules(
                historyUiModule,
                module {
                    single<ActivityHistoryRepository> { activityHistoryRepository }
                    factory { ObserveActivitiesUseCase(activityHistoryRepository = get()) }
                    single<SnapshotFileDeleter> { FakeSnapshotFileDeleter(deleteFromDisk = true) }
                    factory { repeatRouteInto(requests) }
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

    private fun showDetails(activityId: Long) = robot.setContent(
        activityId = activityId,
        onNavigateBack = { navigateBackCalls++ },
        onOpenRoute = { openRouteCalls += requests.pending.value != null }
    )

    @Test
    fun `a double tap on Repeat route opens the Route tab once, with the route ready, and leaves Detail open`() {
        activityHistoryRepository.setActivities(listOf(PLANNED))

        showDetails(activityId = 1L).doubleTapRepeatRoute().waitForIdle().assertActivityShown(PLANNED)

        assertEquals(listOf(true), openRouteCalls)
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `back from the Route tab, the route can be repeated again`() {
        activityHistoryRepository.setActivities(listOf(PLANNED))
        showDetails(activityId = 1L).clickRepeatRoute().waitForIdle()

        composeRule.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        robot.waitForIdle().clickRepeatRoute().waitForIdle()

        assertEquals(listOf(true, true), openRouteCalls)
    }

    @Test
    fun `shows the activity's metrics once loaded`() {
        activityHistoryRepository.setActivities(listOf(FIRST))

        showDetails(activityId = 1L)
            .assertNotLoading()
            .assertActivityShown(FIRST)
    }

    // The locale reaches the screen: the method's qualifiers replace the class's for this case only.
    @Test
    @Config(qualifiers = "de-rDE")
    fun `de-DE shows a comma`() {
        // FIRST: 1000 m at 2.5 m/s (9 km/h).
        activityHistoryRepository.setActivities(listOf(FIRST))

        showDetails(activityId = 1L)
            .assertNotLoading()
            .assertTextShown("1,00 km")
            .assertTextShown("9,0 km/h")
            .assertTextNotShown("1.00 km")
    }

    @Test
    fun `an unknown id shows not found with a way back`() {
        activityHistoryRepository.setActivities(listOf(FIRST))

        showDetails(activityId = 99L)
            .assertNotLoading()
            .assertNotFoundShown()
            .clickBack()

        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `the back button navigates back`() {
        activityHistoryRepository.setActivities(listOf(FIRST))

        showDetails(activityId = 1L).clickBack()

        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `Cancel closes the dialog without deleting`() {
        activityHistoryRepository.setActivities(listOf(FIRST))

        showDetails(activityId = 1L)
            .clickDelete()
            .assertDialogShown()
            .cancelDelete()
            .assertDialogClosed()

        assertEquals(emptyList(), activityHistoryRepository.deletedIds)
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `tapping Delete twice while the first delete is in flight deletes once and navigates back once`() {
        activityHistoryRepository.setActivities(listOf(FIRST))
        val deleteGate = CompletableDeferred<Unit>()
        activityHistoryRepository.deleteActivityGate = deleteGate

        showDetails(activityId = 1L)
            .clickDelete()
            .confirmDeleteTwice()
            .waitForIdle()

        // Both taps have reached the screen; the first delete is still suspended in the repository.
        assertEquals(emptyList(), activityHistoryRepository.deletedIds)
        assertEquals(0, navigateBackCalls)

        deleteGate.complete(Unit)
        robot.waitForIdle()

        assertEquals(listOf(1L), activityHistoryRepository.deletedIds)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `a failed delete shows the error and does not navigate back`() {
        activityHistoryRepository.setActivities(listOf(FIRST))
        activityHistoryRepository.deleteActivityFailure = IllegalStateException("database locked")

        showDetails(activityId = 1L)
            .clickDelete()
            .confirmDelete()
            .assertErrorShown()
            .assertActivityShown(FIRST)

        assertEquals(emptyList(), activityHistoryRepository.deletedIds)
        assertEquals(0, navigateBackCalls)
    }

    @Test
    fun `a failed load shows the error and stops the loading indicator`() {
        activityHistoryRepository.setActivities(listOf(FIRST))
        val loadGate = CompletableDeferred<Unit>()
        activityHistoryRepository.getActivityGate = loadGate
        activityHistoryRepository.getActivityFailure = IllegalStateException("database locked")

        showDetails(activityId = 1L).assertLoading()

        loadGate.complete(Unit)

        robot.waitForIdle()
            .assertNotLoading()
            .assertErrorShown()
            .assertNotFoundShown()
    }

    @Test
    fun `a delete retried while the error of the failed delete is shown navigates back at once`() {
        activityHistoryRepository.setActivities(listOf(FIRST))
        activityHistoryRepository.deleteActivityFailure = IllegalStateException("database locked")
        showDetails(activityId = 1L)
            .clickDelete()
            .confirmDelete()
            .assertErrorShown()

        activityHistoryRepository.deleteActivityFailure = null
        robot.clickDelete().confirmDelete().waitForIdle()

        // The test clock has not passed the snackbar's duration: the error is still shown.
        robot.assertErrorShown()
        assertEquals(listOf(1L), activityHistoryRepository.deletedIds)
        assertEquals(1, navigateBackCalls, "Deleted is handled while the error is shown")
    }

    @Test
    fun `two failed deletes in a row show their errors one after the other`() {
        activityHistoryRepository.setActivities(listOf(FIRST))
        activityHistoryRepository.deleteActivityFailure = IllegalStateException("database locked")

        // Both errors have the same text (every Details error is the general one), so the order
        // can't be seen here; that none is dropped and they come one at a time can.
        showDetails(activityId = 1L)
            .clickDelete()
            .confirmDelete()
            .clickDelete()
            .confirmDelete()
            .assertOneErrorShown()
            .waitForSnackbarToHide()
            .assertOneErrorShown()
            .waitForSnackbarToHide()
            .assertErrorNotShown()
    }

    private companion object {
        val FIRST = activityRecord(id = 1L)

        /** With a route that can be repeated. */
        val PLANNED = FIRST.copy(
            plannedRoutePoints = listOf(Coordinates(47.0, 8.0), Coordinates(47.01, 8.0), Coordinates(47.01, 8.01))
        )
    }
}
