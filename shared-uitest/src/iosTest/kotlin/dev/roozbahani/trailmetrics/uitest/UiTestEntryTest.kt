package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.RouteDraft
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.toSummary
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.RouteDraftStore
import dev.roozbahani.trailmetrics.domain.streak.Streak
import dev.roozbahani.trailmetrics.domain.streak.StreakDeadline
import dev.roozbahani.trailmetrics.domain.tracking.TrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import dev.roozbahani.trailmetrics.shared.di.KoinHelper
import dev.roozbahani.trailmetrics.shared.di.initKoin
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.runTest
import org.koin.core.annotation.KoinInternalApi
import org.koin.core.context.stopKoin
import org.koin.mp.KoinPlatform
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotSame
import kotlin.test.assertTrue

class UiTestEntryTest {

    @AfterTest
    fun tearDown() {
        stopKoin()
    }

    @Test
    fun `KoinHelper and the Koin bindings return the fakes in every scenario`() = runTest {
        UiTestScenario.entries.forEach { scenario ->
            val controls = doInitKoinIosForUiTest(scenario)
            controls.releaseHeldCalls()
            val helper = KoinHelper()

            assertIs<UiTestActivityHistoryRepository>(helper.getActivityHistoryRepository(), "$scenario: history")
            assertIs<UiTestUserProfileRepository>(helper.userProfileRepository(), "$scenario: profile")
            val expectedProfile = if (scenario == UiTestScenario.NoProfile) null else UiTestFixtures.profile
            assertEquals(expectedProfile, helper.userProfileRepository().getUserProfile(), "$scenario")
            assertEquals(UiTestFixtures.start, helper.getCurrentLocationUseCase().invoke(), "$scenario: location")
            val offlineCalls = useUpOfflineDirectionsCall(scenario)
            assertEquals(
                expectedRoute(scenario),
                helper.generateClosedRouteUseCase().invoke(threeWaypointDraft(), ActivityType.Running),
                "$scenario",
            )
            assertEquals(1 + offlineCalls, controls.directionsRequestCount, "$scenario: directions requests")
            assertEquals(1 + offlineCalls, controls.directionsCompletedCount, "$scenario: directions completed")

            val koin = KoinPlatform.getKoin()
            assertIs<UiTestLocationRepository>(koin.get<LocationRepository>(), "$scenario: location binding")
            assertIs<UiTestTrackingServiceLauncher>(koin.get<TrackingServiceLauncher>(), "$scenario: launcher")
            assertIs<UiTestDirectionsRepository>(koin.get<DirectionsRepository>(), "$scenario: directions binding")
            assertSessionStoreBinding(scenario, koin.get<TrackingSessionStore>())
            assertRouteDraftStoreBinding(scenario, koin.get<RouteDraftStore>())
            assertThemeModeRepositoryBinding(scenario, helper.themeModeRepository)
            assertIs<UiTestMapViewModeRepository>(helper.mapViewModeRepository, "$scenario: map view")
            stopKoin()
        }
    }

    @Test
    fun `each streak scenario shows its streak and the others show none`() = runTest {
        val streaks = UiTestScenario.entries.associateWith { scenario ->
            doInitKoinIosForUiTest(scenario)
            KoinHelper().observeStreakUseCase().first().also { stopKoin() }
        }

        assertEquals(
            mapOf(
                UiTestScenario.StreakNotNear to Streak(activeDays = 5, deadline = StreakDeadline.NotNear),
                UiTestScenario.StreakEndsTomorrow to Streak(activeDays = 5, deadline = StreakDeadline.EndsTomorrow),
                UiTestScenario.StreakEndsToday to Streak(activeDays = 5, deadline = StreakDeadline.EndsToday)
            ),
            streaks.filterValues { it != null }
        )
    }

    @Test
    fun `every launch starts with the 2D map whatever an earlier launch chose`() = runTest {
        repeat(2) { launch ->
            doInitKoinIosForUiTest(UiTestScenario.FailedDelete)
            val repository = KoinHelper().mapViewModeRepository
            assertEquals(MapViewMode.TwoD, repository.mapViewMode.value, "launch $launch")

            repository.setMapViewMode(MapViewMode.ThreeD)

            assertEquals(MapViewMode.ThreeD, repository.mapViewMode.value, "launch $launch: chosen")
            stopKoin()
        }
    }

    @OptIn(KoinInternalApi::class)
    @Test
    fun `only a production scenario creates the database or the defaults and none creates location or HTTP`() {
        UiTestScenario.entries.forEach { scenario ->
            // A scenario on a production (Room) store creates the database and one on the production theme
            // repository the user-defaults storage, and only that.
            val usesDatabase = scenario.productionSessionStore != null || scenario.productionRouteDraftStore != null
            val created = setOfNotNull(
                DATABASE.takeIf { usesDatabase },
                KEY_VALUE_STORAGE.takeIf { scenario.productionThemeMode != null }
            )
            val neverCreated = NEVER_CREATED_TYPES - created
            doInitKoinIosForUiTest(scenario)
            resolveEverythingTheAppReaches()

            // The only Koin internal API used: the registry of definitions and their factories.
            val factories = KoinPlatform.getKoin().instanceRegistry.instances.values
            val byType = factories.groupBy { it.beanDefinition.primaryType.qualifiedName }
            neverCreated.forEach { typeName ->
                val definitions = byType[typeName].orEmpty()
                assertTrue(definitions.isNotEmpty(), "$scenario: no definition of $typeName is registered")
                assertTrue(definitions.none { it.isCreated() }, "$scenario: $typeName was created")
            }
            // The same check sees an instance that was created: the fake history repository.
            val historyFactories = byType[ACTIVITY_HISTORY_REPOSITORY].orEmpty()
            assertTrue(historyFactories.all { it.isCreated() }, "$scenario: the check does not see created singles")
            stopKoin()
        }
    }

    @Test
    fun `fakes passed through initKoin's declaration are replaced by the production modules`() = runTest {
        val scenario = UiTestScenario.FailedDelete
        initKoin { modules(uiTestOverrideModule(scenario, UiTestControls(scenario))) }

        val profileRepository = KoinPlatform.getKoin().get<UserProfileRepository>()

        assertFalse(
            profileRepository is UiTestUserProfileRepository,
            "initKoin { modules(...) } kept the fake; the trap the entry avoids is gone"
        )
    }

    @Test
    fun `a second launch after stopKoin has fresh controls and counters and gate and history`() = runTest {
        UiTestScenario.entries.forEach { scenario ->
            val first = doInitKoinIosForUiTest(scenario)
            first.releaseHeldCalls()
            val firstHistory = KoinHelper().getActivityHistoryRepository()
            useUpFailingSave(scenario, firstHistory)
            firstHistory.saveActivity(newActivity)
            useUpOfflineDirectionsCall(scenario)
            KoinHelper().generateClosedRouteUseCase().invoke(threeWaypointDraft(), ActivityType.Running)
            stopKoin()

            val second = doInitKoinIosForUiTest(scenario)
            val history = KoinHelper().getActivityHistoryRepository()

            assertNotSame(first, second, "$scenario: controls")
            assertNotSame(firstHistory, history, "$scenario: history fake")
            assertEquals(listOf(0, 0, 0, 0), second.counters(), "$scenario: counters")
            assertEquals(
                initialHistory(scenario).map { it.toSummary() },
                history.observeActivities().first(),
                "$scenario: history"
            )
            scenario.heldCall?.let { heldCall ->
                val call = startCall(heldCall, history, KoinPlatform.getKoin().get())
                testScheduler.runCurrent()
                assertFalse(call.isCompleted, "$scenario: the second launch's gate is already open")
                second.releaseHeldCalls()
                testScheduler.runCurrent()
            }
            stopKoin()
        }
    }

    @Test
    fun `the scenario a later launch runs is the as-stored one after a seeding or clearing one and itself otherwise`() {
        UiTestScenario.entries.forEach { scenario ->
            val expected = when (scenario) {
                UiTestScenario.PausedSessionInRoomStore -> UiTestScenario.RoomStoredSession
                UiTestScenario.PlannedRouteInRoomStore -> UiTestScenario.RoomStoredRoutePlan
                UiTestScenario.ThemeInUserDefaults -> UiTestScenario.StoredTheme
                else -> scenario
            }
            assertEquals(expected, scenario.scenarioForLaterLaunches, "$scenario")
        }
    }

    /** The in-memory fake, the production store as it is, or the production store prepared at launch. */
    private fun assertSessionStoreBinding(scenario: UiTestScenario, store: TrackingSessionStore) {
        when (scenario.productionSessionStore) {
            null -> assertIs<UiTestTrackingSessionStore>(store, "$scenario: session store")
            UiTestProductionSessionStore.AsStored ->
                assertEquals(PRODUCTION_SESSION_STORE, store::class.qualifiedName, "$scenario: session store")
            UiTestProductionSessionStore.ReplacedByPausedSession, UiTestProductionSessionStore.Cleared ->
                assertIs<UiTestPreparedSessionStore>(store, "$scenario: session store")
        }
    }

    /** The in-memory fake, the production store as it is, or the production store cleared at launch. */
    private fun assertRouteDraftStoreBinding(scenario: UiTestScenario, store: RouteDraftStore) {
        when (scenario.productionRouteDraftStore) {
            null -> assertIs<UiTestRouteDraftStore>(store, "$scenario: route draft store")
            UiTestProductionRouteDraftStore.AsStored ->
                assertEquals(PRODUCTION_ROUTE_DRAFT_STORE, store::class.qualifiedName, "$scenario: route draft store")
            UiTestProductionRouteDraftStore.Cleared ->
                assertIs<UiTestPreparedRouteDraftStore>(store, "$scenario: route draft store")
        }
    }

    /** The in-memory fake, or the production repository as it is (what is stored is cleared before it exists). */
    private fun assertThemeModeRepositoryBinding(scenario: UiTestScenario, repository: ThemeModeRepository) {
        when (scenario.productionThemeMode) {
            null -> assertIs<UiTestThemeModeRepository>(repository, "$scenario: theme")
            UiTestProductionThemeMode.AsStored, UiTestProductionThemeMode.Cleared ->
                assertEquals(PRODUCTION_THEME_MODE_REPOSITORY, repository::class.qualifiedName, "$scenario: theme")
        }
    }

    /**
     * Makes the failing first directions call of a scenario that has one ([UiTestScenario.NoConnectionThenRoute]),
     * so that the next call returns the route; returns how many calls it made.
     */
    private suspend fun useUpOfflineDirectionsCall(scenario: UiTestScenario): Int {
        if (!scenario.firstDirectionsHasNoConnection) return 0
        assertFailsWith<RouteError.NoConnection>("$scenario: first directions call") {
            KoinHelper().generateClosedRouteUseCase().invoke(threeWaypointDraft(), ActivityType.Running)
        }
        return 1
    }

    /** The route a directions call for [threeWaypointDraft] returns: through its points, or the fixed one. */
    private fun expectedRoute(scenario: UiTestScenario) = if (scenario.directionsFollowPins) {
        val draft = threeWaypointDraft()
        UiTestFixtures.routeThroughPins(draft.startPoint.coordinates, draft.waypoints.map { it.coordinates })
    } else {
        UiTestFixtures.route
    }

    private fun threeWaypointDraft() = RouteDraft(
        startPoint = RoutePoint(UiTestFixtures.start, order = 0),
        waypoints = UiTestFixtures.route.points.take(3)
    )

    private fun resolveEverythingTheAppReaches() {
        val helper = KoinHelper()
        helper.getActivityHistoryRepository()
        helper.getCurrentLocationUseCase()
        helper.generateClosedRouteUseCase()
        helper.userProfileRepository()
        helper.trackingSessionManager()
        helper.saveActivityUseCase()
        helper.observeActivitiesUseCase()
        helper.trackingMetricsUseCase()
        helper.clock()
        helper.routeDraftKeeper()
        helper.themeModeRepository
        helper.mapViewModeRepository
        helper.observeStreakUseCase
        val koin = KoinPlatform.getKoin()
        koin.get<LocationRepository>()
        koin.get<TrackingServiceLauncher>()
        koin.get<DirectionsRepository>()
    }

    private companion object {
        const val ACTIVITY_HISTORY_REPOSITORY =
            "dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository"

        // By name: shared-uitest's test classpath doesn't have Room or Ktor, so their class literals
        // can't be used here. Each name must match a registered definition, so a rename fails.
        const val DATABASE = "dev.roozbahani.trailmetrics.data.local.database.TrailMetricsDatabase"
        const val PRODUCTION_SESSION_STORE =
            "dev.roozbahani.trailmetrics.data.local.repository.TrackingSessionStoreImpl"
        const val PRODUCTION_ROUTE_DRAFT_STORE =
            "dev.roozbahani.trailmetrics.data.local.repository.RouteDraftStoreImpl"
        const val PRODUCTION_THEME_MODE_REPOSITORY =
            "dev.roozbahani.trailmetrics.data.settings.ThemeModeRepositoryImpl"
        const val KEY_VALUE_STORAGE = "dev.roozbahani.trailmetrics.data.common.KeyValueStorage"

        val NEVER_CREATED_TYPES = listOf(
            DATABASE,
            "dev.roozbahani.trailmetrics.data.location.IosLocationRepositoryImpl",
            "io.ktor.client.HttpClient",
            KEY_VALUE_STORAGE
        )
    }
}
