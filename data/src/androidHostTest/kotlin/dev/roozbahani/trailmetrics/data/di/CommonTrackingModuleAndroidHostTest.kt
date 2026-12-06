package dev.roozbahani.trailmetrics.data.di

import android.content.Context
import androidx.room3.Room
import androidx.sqlite.driver.AndroidSQLiteDriver
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.fakes.FakeClock
import dev.roozbahani.trailmetrics.data.fakes.FakeLocationRepository
import dev.roozbahani.trailmetrics.data.fakes.FakeLogger
import dev.roozbahani.trailmetrics.data.fakes.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.data.local.dao.TrackingSessionDao
import dev.roozbahani.trailmetrics.data.local.dao.TrackingSessionPlanDao
import dev.roozbahani.trailmetrics.data.local.database.RoomWriteTransaction
import dev.roozbahani.trailmetrics.data.local.database.TrailMetricsDatabase
import dev.roozbahani.trailmetrics.data.local.database.WriteTransaction
import dev.roozbahani.trailmetrics.data.local.repository.TrackingSessionStoreImpl
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.tracking.TrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.Logger
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.qualifier.named
import org.koin.dsl.koinApplication
import org.koin.dsl.module
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotSame
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * [commonTrackingModule] on a real in-memory database (its DAOs and write transaction) and fakes of the other
 * things it gets: every definition resolves, with the scope the module declares.
 */
@OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement
@RunWith(RobolectricTestRunner::class) // Room on the platform SQLite that Robolectric provides
@Config(sdk = [35])
class CommonTrackingModuleAndroidHostTest {

    private val database: TrailMetricsDatabase =
        Room.inMemoryDatabaseBuilder<TrailMetricsDatabase>(ApplicationProvider.getApplicationContext<Context>())
            .setDriver(AndroidSQLiteDriver())
            .build()

    private val launcher = FakeTrackingServiceLauncher()

    private val koinApp = koinApplication {
        modules(
            commonTrackingModule,
            module {
                single<TrackingSessionDao> { database.trackingSessionDao() }
                single<TrackingSessionPlanDao> { database.trackingSessionPlanDao() }
                single<WriteTransaction> { RoomWriteTransaction(database) }
                single<Clock> { FakeClock() }
                single<CoroutineDispatcher>(ioDispatcherQualifier) { UnconfinedTestDispatcher() }
                single<LocationRepository> { FakeLocationRepository() }
                single<TrackingServiceLauncher> { launcher }
                single<Logger> { FakeLogger() }
                factory { UpdateTrackingStateUseCase() }
            }
        )
    }
    private val koin = koinApp.koin

    @After
    fun tearDown() {
        // The module's scope runs on Dispatchers.Default and lives as long as the graph: end it with the test.
        koin.get<CoroutineScope>(named("trackingScope")).cancel()
        koinApp.close()
        database.close()
    }

    @Test
    fun `the tracking scope is one live scope`() {
        val scope = koin.get<CoroutineScope>(named("trackingScope"))

        assertSame(scope, koin.get<CoroutineScope>(named("trackingScope")))
        assertTrue(scope.coroutineContext[Job]?.isActive == true)
    }

    @Test
    fun `the speed calculator is a factory`() {
        assertNotSame(koin.get<SpeedCalculator>(), koin.get<SpeedCalculator>())
    }

    @Test
    fun `the session store is the Room store, one per graph`() {
        val store = koin.get<TrackingSessionStore>()

        assertIs<TrackingSessionStoreImpl>(store)
        assertSame(store, koin.get<TrackingSessionStore>())
    }

    // Resolved only: a started session would save on the module's Dispatchers.Default scope, racing the database's
    // close in tearDown. The manager's behavior is the domain's tests' and the tracking service's tests'.
    @Test
    fun `the session manager is one per graph and starts idle`() {
        val manager = koin.get<TrackingSessionManager>()

        assertSame(manager, koin.get<TrackingSessionManager>())
        assertIs<TrackingState.Idle>(manager.currentState.value)
        assertEquals(0, launcher.starts)
    }
}
