package dev.roozbahani.trailmetrics.shared.di

import dev.roozbahani.trailmetrics.data.local.dao.ActivityDao
import dev.roozbahani.trailmetrics.data.local.dao.RouteDraftDao
import dev.roozbahani.trailmetrics.data.local.dao.TrackingSessionDao
import dev.roozbahani.trailmetrics.data.local.dao.TrackingSessionPlanDao
import dev.roozbahani.trailmetrics.data.local.database.WriteTransaction
import dev.roozbahani.trailmetrics.data.local.database.TrailMetricsDatabase
import dev.roozbahani.trailmetrics.data.local.entity.ActivityEntity
import dev.roozbahani.trailmetrics.data.local.entity.ActivitySummaryRow
import dev.roozbahani.trailmetrics.data.local.entity.RouteDraftEntity
import dev.roozbahani.trailmetrics.data.local.entity.TrackingSessionEntity
import dev.roozbahani.trailmetrics.data.local.entity.TrackingSessionPlanPointEntity
import dev.roozbahani.trailmetrics.data.local.entity.TrackingSessionPointEntity
import dev.roozbahani.trailmetrics.data.settings.MapViewModeRepositoryImpl
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.tracking.TrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flowOf
import org.koin.core.annotation.KoinInternalApi
import org.koin.core.context.stopKoin
import org.koin.core.module.Module
import org.koin.dsl.module
import kotlin.test.assertIs
import kotlin.test.assertTrue

/**
 * Starts the graph [initKoin] builds, loads [overrides] over it and resolves every definition in the
 * registry. A binding that is missing or wrong in a real module makes the definition that needs it
 * fail with Koin's NoDefinitionFoundException (named in the message).
 *
 * [notResolved] lists the qualified names of definitions whose real binding needs a device and is
 * therefore not resolved; every consumer of one is overridden. koin-test's own `checkModules` is
 * deprecated and its `verify` only checks constructors by reflection on the JVM, so neither is used.
 */
@OptIn(KoinInternalApi::class)
internal fun checkKoinGraph(overrides: List<Module>, notResolved: Set<String>) {
    val koin = initKoin().koin
    try {
        koin.loadModules(overrides, allowOverride = true)
        val definitions = koin.instanceRegistry.instances.values.map { it.beanDefinition }.toSet()
        val resolved = definitions
            .filter { it.primaryType.qualifiedName !in notResolved + DEVICE_BOUND }
            .onEach { koin.get<Any>(it.primaryType, it.qualifier) }
        assertTrue(
            resolved.any { it.primaryType == TrackingSessionManager::class },
            "The graph has no TrackingSessionManager definition: the check resolved ${resolved.size} definitions"
        )
        assertIs<MapViewModeRepositoryImpl>(koin.get<MapViewModeRepository>())
    } finally {
        stopKoin()
    }
}

// Room's generated database class cannot be faked and needs a device to open: its consumer, the DAO, is overridden.
private val DEVICE_BOUND = setOf(TrailMetricsDatabase::class.qualifiedName!!)

internal class FakeActivityDao : ActivityDao {
    override suspend fun insert(activity: ActivityEntity): Long = 0L
    override fun observeSummaries(): Flow<List<ActivitySummaryRow>> = emptyFlow()
    override suspend fun getById(id: Long): ActivityEntity? = null
    override suspend fun delete(id: Long) = Unit
}

internal class FakeTrackingSessionDao : TrackingSessionDao {
    override suspend fun upsertSession(session: TrackingSessionEntity) = Unit
    override suspend fun insertPoints(points: List<TrackingSessionPointEntity>) = Unit
    override suspend fun getSession(): TrackingSessionEntity? = null
    override suspend fun getPoints(): List<TrackingSessionPointEntity> = emptyList()
    override suspend fun getPoint(sequence: Int): TrackingSessionPointEntity? = null
    override suspend fun countPoints(): Int = 0
    override suspend fun deletePointsFrom(fromSequence: Int) = Unit
    override suspend fun deleteSession() = Unit
}

internal class FakeTrackingSessionPlanDao : TrackingSessionPlanDao {
    override suspend fun insert(points: List<TrackingSessionPlanPointEntity>) = Unit
    override suspend fun getAll(): List<TrackingSessionPlanPointEntity> = emptyList()
    override suspend fun count(): Int = 0
    override suspend fun deleteAll() = Unit
}

internal class FakeWriteTransaction : WriteTransaction {
    override suspend fun run(block: suspend () -> Unit) = block()
}

internal class FakeRouteDraftDao : RouteDraftDao {
    override suspend fun upsert(draft: RouteDraftEntity) = Unit
    override suspend fun get(): RouteDraftEntity? = null
    override suspend fun clear() = Unit
}

internal class FakeLocationRepository : LocationRepository {
    override suspend fun getCurrentLocation(): Result<Coordinates> = Result.success(Coordinates(0.0, 0.0))
    override fun observeLocationUpdates(): Flow<LocationUpdate> = emptyFlow()
}

internal class FakeCompassRepository : CompassRepository {
    override fun observeHeading(near: Coordinates): Flow<Double?> = flowOf(null)
}

internal class FakeTrackingServiceLauncher : TrackingServiceLauncher {
    override fun start() = Unit
    override fun stop() = Unit
}

/** The fakes of what both platforms replace: the DAOs, the location source, the compass and the tracking service. */
internal val commonFakesModule = module {
    single<ActivityDao> { FakeActivityDao() }
    single<TrackingSessionDao> { FakeTrackingSessionDao() }
    single<TrackingSessionPlanDao> { FakeTrackingSessionPlanDao() }
    single<WriteTransaction> { FakeWriteTransaction() }
    single<RouteDraftDao> { FakeRouteDraftDao() }
    single<LocationRepository> { FakeLocationRepository() }
    single<CompassRepository> { FakeCompassRepository() }
    single<TrackingServiceLauncher> { FakeTrackingServiceLauncher() }
}
