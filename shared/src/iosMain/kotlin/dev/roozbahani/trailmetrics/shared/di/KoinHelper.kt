package dev.roozbahani.trailmetrics.shared.di

import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.route.RouteDraftKeeper
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveActivitiesUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveRepeatPositionUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveStreakUseCase
import dev.roozbahani.trailmetrics.domain.usecase.RepeatRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
import dev.roozbahani.trailmetrics.domain.usecase.TrackingMetricsUseCase
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.SnapshotFileDeleter
import org.koin.core.component.KoinComponent
import org.koin.core.component.inject

class KoinHelper : KoinComponent {
    private val activityHistoryRepository: ActivityHistoryRepository by inject()
    private val currentLocationUseCase: GetCurrentLocationUseCase by inject()
    private val closedRouteUseCase: GenerateClosedRouteUseCase by inject()
    private val userProfileRepositoryDep: UserProfileRepository by inject()
    private val trackingSessionManagerDep: TrackingSessionManager by inject()
    private val saveActivityUseCaseDep: SaveActivityUseCase by inject()
    private val observeActivitiesUseCaseDep: ObserveActivitiesUseCase by inject()
    private val trackingMetricsUseCaseDep: TrackingMetricsUseCase by inject()
    private val clockDep: Clock by inject()
    private val routeDraftKeeperDep: RouteDraftKeeper by inject()
    private val snapshotFileDeleterDep: SnapshotFileDeleter by inject()

    val themeModeRepository: ThemeModeRepository by inject()
    val mapViewModeRepository: MapViewModeRepository by inject()
    val compassRepository: CompassRepository by inject()
    val observeStreakUseCase: ObserveStreakUseCase by inject()
    val repeatRouteUseCase: RepeatRouteUseCase by inject()
    val repeatRouteRequests: RepeatRouteRequests by inject()
    val observeRepeatPositionUseCase: ObserveRepeatPositionUseCase by inject()

    fun getActivityHistoryRepository(): ActivityHistoryRepository = activityHistoryRepository
    fun getCurrentLocationUseCase(): GetCurrentLocationUseCase = currentLocationUseCase
    fun generateClosedRouteUseCase(): GenerateClosedRouteUseCase = closedRouteUseCase
    fun userProfileRepository(): UserProfileRepository = userProfileRepositoryDep
    fun trackingSessionManager(): TrackingSessionManager = trackingSessionManagerDep
    fun saveActivityUseCase(): SaveActivityUseCase = saveActivityUseCaseDep
    fun observeActivitiesUseCase(): ObserveActivitiesUseCase = observeActivitiesUseCaseDep
    fun trackingMetricsUseCase(): TrackingMetricsUseCase = trackingMetricsUseCaseDep
    fun clock(): Clock = clockDep
    fun snapshotFileDeleter(): SnapshotFileDeleter = snapshotFileDeleterDep

    /** A new keeper for each KoinHelper (a factory binding): one per route screen. */
    fun routeDraftKeeper(): RouteDraftKeeper = routeDraftKeeperDep
}
