package dev.roozbahani.trailmetrics

import dev.roozbahani.trailmetrics.core.testing.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.core.testing.FakeClock
import dev.roozbahani.trailmetrics.core.testing.FakeCompassRepository
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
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
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.route.RouteDraftKeeper
import dev.roozbahani.trailmetrics.domain.route.RouteDraftSaver
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
import dev.roozbahani.trailmetrics.domain.usecase.TrackingMetricsUseCase
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.CalorieCalculator
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.Logger
import dev.roozbahani.trailmetrics.domain.util.SnapshotFileDeleter
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.rules.ExternalResource
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module

/** Starts Koin with the app's modules over fakes before the Activity is launched, and stops it after. */
@OptIn(ExperimentalCoroutinesApi::class) // setMain and the test dispatchers have no stable replacement
internal class FakeGraphRule : ExternalResource() {

    val themeModeRepository = FakeThemeModeRepository()

    /** What the launch offers when it holds a session. */
    val trackingSessionStore = FakeTrackingSessionStore()

    private val scheduler = TestCoroutineScheduler()
    private val scope = CoroutineScope(SupervisorJob() + UnconfinedTestDispatcher(scheduler))
    private val locationRepository = FakeLocationRepository(Result.success(Coordinates(52.52, 13.405)))

    private val directionsRepository = object : DirectionsRepository {
        override suspend fun getClosedRoute(
            startPoint: Coordinates,
            waypoints: List<Coordinates>,
            travelMode: TravelMode
        ): Result<Route> =
            Result.failure(UnsupportedOperationException("not used"))
    }

    private val edges = module {
        single<ThemeModeRepository> { themeModeRepository }
        single<UserProfileRepository> { FakeUserProfileRepository() }
        single<Logger> { FakeLogger() }
        single { GetCurrentLocationUseCase(locationRepository) }
        single { GenerateClosedRouteUseCase(directionsRepository) }
        single { RouteDraftKeeper(RouteDraftSaver(FakeRouteDraftStore(), FakeLogger(), scope)) }
        factory { noStreak() }
        single { RepeatRouteRequests() }
        factory { repeatPositionFrom(locationRepository) }
        single<MapViewModeRepository> { FakeMapViewModeRepository(MapViewMode.TwoD) }
        single<CompassRepository> { FakeCompassRepository() }
        single<Clock> { FakeClock() }
        single { CalorieCalculator() }
        single { TrackingMetricsUseCase(get()) }
        single { SaveActivityUseCase(FakeActivityHistoryRepository(), get(), get()) }
        single<SnapshotFileDeleter> { FakeSnapshotFileDeleter(deleteFromDisk = false) }
        single {
            TrackingSessionManager(
                locationRepository = locationRepository,
                updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
                trackingServiceLauncher = FakeTrackingServiceLauncher(),
                speedCalculator = SpeedCalculator(),
                clock = FakeClock(),
                logger = FakeLogger(),
                trackingSessionStore = trackingSessionStore,
                scope = scope
            )
        }
    }

    override fun before() {
        Dispatchers.setMain(UnconfinedTestDispatcher(scheduler))
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = FakeGoogleMap()
        startKoin { modules(trailMetricsAppModules + edges) }
    }

    override fun after() {
        stopKoin()
        scope.cancel()
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
        Dispatchers.resetMain()
    }
}
