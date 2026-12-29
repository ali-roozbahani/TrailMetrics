package dev.roozbahani.trailmetrics

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.annotation.StringRes
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeClock
import dev.roozbahani.trailmetrics.core.testing.FakeCompassRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLogger
import dev.roozbahani.trailmetrics.core.testing.FakeMapViewModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeRouteDraftStore
import dev.roozbahani.trailmetrics.core.testing.FakeSnapshotFileDeleter
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.core.testing.repeatPositionFrom
import dev.roozbahani.trailmetrics.core.testing.repeatRouteInto
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.model.isWaitingForFirstFix
import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.route.RouteDraftKeeper
import dev.roozbahani.trailmetrics.domain.route.RouteDraftSaver
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveActivitiesUseCase
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
import dev.roozbahani.trailmetrics.domain.usecase.TrackingMetricsUseCase
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.CalorieCalculator
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.Logger
import dev.roozbahani.trailmetrics.domain.util.SnapshotFileDeleter
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import dev.roozbahani.trailmetrics.feature.history.di.historyUiModule
import dev.roozbahani.trailmetrics.feature.route.di.routeModule
import dev.roozbahani.trailmetrics.feature.tracking.di.trackingUiModule
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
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
import org.koin.core.module.dsl.viewModelOf
import org.koin.dsl.module
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowToast
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue
import dev.roozbahani.trailmetrics.feature.tracking.R as TrackingR

/**
 * The notification's Stop from [MainActivity]'s request to the stop sheet: the app's own composition root, navigation
 * and screens on fakes. A session that is only in the store is what a killed process leaves; the emulator test
 * (`NotificationStopOpensStopSheetTest`) cannot kill the process it runs in. The map is not rendered (no Maps SDK on
 * the JVM).
 */
@RunWith(RobolectricTestRunner::class)
// not TrailMetricsApplication: it would start the real Koin
@Config(sdk = [35], application = Application::class, qualifiers = "w411dp-h891dp")
class NotificationStopOnStoredSessionTest {

    @get:Rule
    val rule = createAndroidComposeRule<ComponentActivity>()

    private val scheduler = TestCoroutineScheduler()

    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private val dispatcher = UnconfinedTestDispatcher(scheduler)
    private val sessionScope = CoroutineScope(SupervisorJob() + dispatcher)
    private val locationRepository = FakeLocationRepository(Result.success(START))
    private val clock = FakeClock()
    private val store = FakeTrackingSessionStore()
    private val launcher = FakeTrackingServiceLauncher()
    private val manager = TrackingSessionManager(
        locationRepository = locationRepository,
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = launcher,
        speedCalculator = SpeedCalculator(),
        clock = clock,
        logger = FakeLogger(),
        trackingSessionStore = store,
        scope = sessionScope
    )
    private val stopTrackingRequested = mutableStateOf(false)
    private val openTrackingRequested = mutableStateOf(false)

    @OptIn(ExperimentalCoroutinesApi::class) // setMain has no stable replacement
    @Before
    fun setUp() {
        Dispatchers.setMain(dispatcher)
        val history = FakeActivityHistoryRepository().apply { setActivities(emptyList()) }
        startKoin {
            modules(
                routeModule,
                historyUiModule,
                trackingUiModule,
                module {
                    single { manager }
                    viewModelOf(::SavedSessionOfferViewModel)
                    single<Logger> { FakeLogger() }
                    single<Clock> { clock }
                    single { CalorieCalculator() }
                    single { TrackingMetricsUseCase(get()) }
                    single { SaveActivityUseCase(history, CalorieCalculator(), clock) }
                    single<ActivityHistoryRepository> { history }
                    factory { ObserveActivitiesUseCase(activityHistoryRepository = get()) }
                    single<SnapshotFileDeleter> { FakeSnapshotFileDeleter(deleteFromDisk = false) }
                    single<UserProfileRepository> { FakeUserProfileRepository(UserProfile(weightKg = 70.0)) }
                    single<MapViewModeRepository> { FakeMapViewModeRepository() }
                    single<CompassRepository> { FakeCompassRepository() }
                    single<ThemeModeRepository> { FakeThemeModeRepository() }
                    factory { GetCurrentLocationUseCase(locationRepository) }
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
        sessionScope.cancel()
        Dispatchers.resetMain()
    }

    private fun storeSession() {
        store.stored = STORED
        store.storedActivityType = ActivityType.Running
        store.storedStartedAtEpochMillis = 0L
    }

    private fun showApp() {
        rule.setContent {
            TrailMetricsTheme {
                CompositionLocalProvider(LocalInspectionMode provides true) {
                    TrailMetricsRoot(
                        stopTrackingRequested = stopTrackingRequested,
                        openTrackingRequested = openTrackingRequested
                    )
                }
            }
        }
        rule.waitForIdle()
    }

    private fun string(@StringRes id: Int): String = rule.activity.getString(id)

    private fun tab(@StringRes name: Int) = rule.onNode(hasText(string(name)) and isSelectable())

    private fun inWindowOf(@StringRes title: Int) =
        hasAnyAncestor(isDialog() and hasAnyDescendant(hasText(string(title))))

    private fun assertSheetShown() = rule.onNodeWithText(string(TrackingR.string.title_stop_sheet)).assertIsDisplayed()

    private fun assertSheetNotShown() =
        rule.onNodeWithText(string(TrackingR.string.title_stop_sheet)).assertDoesNotExist()

    private fun closeSheet() {
        rule.onNode(
            SemanticsMatcher.keyIsDefined(SemanticsActions.Dismiss) and inWindowOf(TrackingR.string.title_stop_sheet)
        ).performSemanticsAction(SemanticsActions.Dismiss)
        rule.waitForIdle()
    }

    /** The sheet's Discard by its click action: under Robolectric a touch does not reach the sheet's window. */
    private fun discardFromSheet() {
        rule.onNode(
            hasText(string(TrackingR.string.btn_tracking_discard)) and hasClickAction() and
                inWindowOf(TrackingR.string.title_stop_sheet)
        ).performSemanticsAction(SemanticsActions.OnClick)
        rule.onNode(
            hasText(string(TrackingR.string.dialog_discard_confirm)) and hasClickAction() and
                inWindowOf(TrackingR.string.dialog_discard_title)
        ).performClick()
        rule.waitForIdle()
    }

    @Test
    fun `a Stop that opens a new process shows the sheet over the stored session, and closing it leaves it paused`() {
        storeSession()
        stopTrackingRequested.value = true

        showApp()

        assertSheetShown()
        assertIs<TrackingState.Paused>(manager.currentState.value)
        assertEquals<TrackingState?>(STORED, store.stored)

        closeSheet()

        assertSheetNotShown()
        rule.onNode(hasText(string(TrackingR.string.btn_tracking_resume)) and hasClickAction()).assertExists()
        assertIs<TrackingState.Paused>(manager.currentState.value)
        assertEquals<TrackingState?>(STORED, store.stored)
        assertEquals(0, launcher.startCalls, "nothing records by itself")
    }

    @Test
    fun `a Stop while the launch still reads the store opens one Tracking screen, with Route under it`() {
        storeSession()
        store.loadGate = CompletableDeferred()
        showApp()
        stopTrackingRequested.value = true
        rule.waitForIdle()
        assertSheetNotShown()

        store.loadGate?.complete(Unit)
        rule.waitForIdle()
        assertSheetShown()
        discardFromSheet()

        tab(R.string.tab_route).assertIsSelected()
        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
        assertEquals(0, launcher.startCalls)
        assertEquals(1, launcher.stopCalls, "the service ends with the discard")
    }

    @Test
    fun `a Stop from History shows the sheet, and closing it records on`() {
        showApp()
        tab(R.string.tab_history).performClick()
        manager.start(START, ActivityType.Running)
        rule.waitForIdle()

        stopTrackingRequested.value = true
        rule.waitForIdle()

        assertSheetShown()
        assertIs<TrackingState.Paused>(manager.currentState.value)
        assertEquals(0, launcher.stopCalls, "the service, and its notification with it, stays")

        closeSheet()

        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertSheetNotShown()
    }

    // The app was swiped away while the session waited: the service kept the process and the session. Its path holds
    // the point it was started at, so there is a screen to open.
    @Test
    fun `a Stop before the first fix, with no Tracking screen left, shows the short sheet`() {
        manager.start(START, ActivityType.Running)
        assertTrue(manager.currentState.value.isWaitingForFirstFix())
        stopTrackingRequested.value = true

        showApp()

        assertSheetShown()
        rule.onNodeWithText("Record at least", substring = true).assertExists()
        rule.onNodeWithText(string(TrackingR.string.btn_stop_sheet_save)).assertDoesNotExist()

        discardFromSheet()

        tab(R.string.tab_route).assertIsSelected()
        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertNull(store.stored)
        assertEquals(1, launcher.stopCalls, "the service, and its notification with it, ends with the discard")
        assertEquals(1, launcher.startCalls)
    }

    @Test
    fun `the notification's body before the first fix opens the Tracking screen, still waiting`() {
        showApp()
        manager.start(START, ActivityType.Running)

        openTrackingRequested.value = true
        rule.waitForIdle()

        rule.onNodeWithText(string(TrackingR.string.msg_finding_location)).assertExists()
        rule.onNode(hasText(string(TrackingR.string.btn_tracking_stop)) and hasClickAction()).assertExists()
        assertTrue(manager.currentState.value.isWaitingForFirstFix())
        assertEquals(1, launcher.startCalls)
    }

    @Test
    fun `a Stop on the open Tracking screen opens no second one`() {
        manager.start(START, ActivityType.Running)
        showApp()
        rule.onNode(hasText(string(TrackingR.string.btn_tracking_pause)) and hasClickAction()).assertExists()

        stopTrackingRequested.value = true
        rule.waitForIdle()
        assertSheetShown()
        discardFromSheet()

        tab(R.string.tab_route).assertIsSelected()
        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertEquals(1, launcher.startCalls)
    }

    @Test
    fun `a Stop that cannot read the stored session says so, stays on Route and loses nothing`() {
        storeSession()
        store.loadFailure = IllegalStateException("unreadable")
        stopTrackingRequested.value = true

        showApp()

        assertEquals(string(R.string.saved_session_restore_failed), ShadowToast.getTextOfLatestToast())
        tab(R.string.tab_route).assertIsSelected()
        assertEquals<TrackingState?>(STORED, store.stored)
    }

    @Test
    fun `a Stop with no session leaves the app on Route`() {
        stopTrackingRequested.value = true

        showApp()

        tab(R.string.tab_route).assertIsSelected()
        assertSheetNotShown()
        assertNull(ShadowToast.getLatestToast())
        assertEquals(0, launcher.startCalls)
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
        val STORED = TrackingState.Paused(
            TrackingMetrics(
                elapsedMillis = 60_000L,
                lastUpdateElapsedRealtimeMillis = 0L,
                distanceMeters = 250.0,
                path = listOf(START, Coordinates(latitude = 52.5222, longitude = 13.405))
            )
        )
    }
}
