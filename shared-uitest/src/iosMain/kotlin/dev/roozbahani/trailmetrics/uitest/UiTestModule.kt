package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.RouteDraftStore
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.tracking.TrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.LocalTimeZone
import org.koin.core.module.Module
import org.koin.dsl.module

/**
 * The bindings that replace the production ones in UI-test mode. With these ten overridden (a scenario
 * with a [UiTestScenario.fixedNowEpochMillis] also fixes the wall clock and the time zone),
 * nothing resolves the Room database, the iOS location and compass repositories, the HTTP client or the
 * user-defaults storage, so Koin (whose singles are lazy) never creates them.
 *
 * The exception is a scenario on the production session store ([UiTestScenario.productionSessionStore]): its
 * session store is [productionSessionStore], the production (Room) binding that [doInitKoinIosForUiTest]
 * resolved before this module replaced it, used as it is or wrapped in [UiTestPreparedSessionStore]; such a
 * scenario creates the Room database, nothing else of the list above. The same holds for a scenario on the
 * production route-draft store ([UiTestScenario.productionRouteDraftStore]): [productionRouteDraftStore]. A scenario
 * on the production theme repository ([UiTestScenario.productionThemeMode]) gets [productionThemeModeRepository] and
 * creates the user-defaults storage, no database.
 */
internal fun uiTestOverrideModule(
    scenario: UiTestScenario,
    controls: UiTestControls,
    productionSessionStore: TrackingSessionStore? = null,
    productionRouteDraftStore: RouteDraftStore? = null,
    productionThemeModeRepository: ThemeModeRepository? = null
): Module = module {
    single<LocationRepository> {
        UiTestLocationRepository(
            walksRoute = scenario.walksRoute,
            controls = controls,
            issue = scenario.locationIssue,
            holdsWalkUntilRelease = scenario.holdsWalkUntilRelease,
            onlyFix = scenario.onlyFix,
            fixesPerCollection = scenario.fixesPerCollection
        )
    }
    single<CompassRepository> { UiTestCompassRepository() }
    single<TrackingServiceLauncher> { UiTestTrackingServiceLauncher() }
    single<TrackingSessionStore> {
        sessionStoreOf(scenario, controls, productionSessionStore)
    }
    single<RouteDraftStore> { routeDraftStoreOf(scenario, controls, productionRouteDraftStore) }
    single<DirectionsRepository> { UiTestDirectionsRepository(scenario, controls) }
    single<ActivityHistoryRepository> { UiTestActivityHistoryRepository(scenario, controls) }
    single<UserProfileRepository> {
        UiTestUserProfileRepository(initialProfile = if (scenario.seedsProfile) UiTestFixtures.profile else null)
    }
    single<ThemeModeRepository> { themeModeRepositoryOf(scenario, productionThemeModeRepository) }
    single<MapViewModeRepository> { UiTestMapViewModeRepository() }
    scenario.fixedNowEpochMillis?.let { now ->
        single<Clock> { UiTestFixedClock(now) }
        single<LocalTimeZone> { UiTestUtcTimeZone }
    }
}

private fun themeModeRepositoryOf(
    scenario: UiTestScenario,
    productionThemeModeRepository: ThemeModeRepository?
): ThemeModeRepository =
    if (scenario.productionThemeMode == null) {
        UiTestThemeModeRepository(unstorableTheme = scenario.unstorableTheme)
    } else {
        checkNotNull(productionThemeModeRepository) { "UI test: $scenario needs the production theme repository" }
    }

private fun routeDraftStoreOf(
    scenario: UiTestScenario,
    controls: UiTestControls,
    productionRouteDraftStore: RouteDraftStore?
): RouteDraftStore {
    val production = scenario.productionRouteDraftStore ?: return UiTestRouteDraftStore()
    val store = checkNotNull(productionRouteDraftStore) { "UI test: $scenario needs the production route-draft store" }
    return when (production) {
        UiTestProductionRouteDraftStore.AsStored -> store
        UiTestProductionRouteDraftStore.Cleared -> UiTestPreparedRouteDraftStore(store, controls)
    }
}

private fun sessionStoreOf(
    scenario: UiTestScenario,
    controls: UiTestControls,
    productionSessionStore: TrackingSessionStore?
): TrackingSessionStore {
    val production = scenario.productionSessionStore
        ?: return UiTestTrackingSessionStore(controls, scenario.storedSession(), sessionStore = scenario.sessionStore)
    val store = checkNotNull(productionSessionStore) { "UI test: $scenario needs the production session store" }
    return when (production) {
        UiTestProductionSessionStore.AsStored -> store
        UiTestProductionSessionStore.ReplacedByPausedSession ->
            UiTestPreparedSessionStore(store, seed = UiTestFixtures.pausedSession, controls = controls)
        UiTestProductionSessionStore.Cleared -> UiTestPreparedSessionStore(store, seed = null, controls = controls)
    }
}

private fun UiTestScenario.storedSession(): StoredTrackingSession? =
    when (sessionStore) {
        UiTestSessionStore.StoresPausedSession, UiTestSessionStore.StoresPausedSessionAndFailsAtStop ->
            UiTestFixtures.pausedSession
        UiTestSessionStore.StoresPlannedSession -> UiTestFixtures.plannedSession
        UiTestSessionStore.Empty, UiTestSessionStore.FailsEverySave, UiTestSessionStore.FailsSavesAfterLocationIssue,
        UiTestSessionStore.ProductionReplacedByPausedSession, UiTestSessionStore.ProductionAsStored,
        UiTestSessionStore.ProductionCleared -> null
    }
