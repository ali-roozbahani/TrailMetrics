package dev.roozbahani.trailmetrics.data.di

import dev.roozbahani.trailmetrics.data.common.SystemTimeZone
import dev.roozbahani.trailmetrics.data.fakes.FakeActivityHistoryRepository
import dev.roozbahani.trailmetrics.data.fakes.FakeClock
import dev.roozbahani.trailmetrics.data.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.data.fakes.FakeLocationRepository
import dev.roozbahani.trailmetrics.domain.model.ActivitiesUpdate
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveActivitiesUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveStreakUseCase
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
import dev.roozbahani.trailmetrics.domain.usecase.TrackingMetricsUseCase
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.CalorieCalculator
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.LocalTimeZone
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Test
import org.koin.dsl.koinApplication
import org.koin.dsl.module
import kotlin.test.assertEquals
import kotlin.test.assertNotSame

/** [useCaseModule] on fakes of what it gets: every definition resolves, as a new instance each time. */
class UseCaseModuleTest {

    private val location = Coordinates(47.37, 8.54)

    private val koinApp = koinApplication {
        modules(
            useCaseModule,
            module {
                single<DirectionsRepository> { FakeDirectionsRepository() }
                single<LocationRepository> { FakeLocationRepository(Result.success(location)) }
                single<ActivityHistoryRepository> { FakeActivityHistoryRepository() }
                single<Clock> { FakeClock() }
                single<LocalTimeZone> { SystemTimeZone() }
            }
        )
    }
    private val koin = koinApp.koin

    @After
    fun tearDown() {
        koinApp.close()
    }

    @Test
    fun `every use case resolves and is a factory`() {
        assertNotSame(koin.get<GenerateClosedRouteUseCase>(), koin.get<GenerateClosedRouteUseCase>())
        assertNotSame(koin.get<GetCurrentLocationUseCase>(), koin.get<GetCurrentLocationUseCase>())
        assertNotSame(koin.get<UpdateTrackingStateUseCase>(), koin.get<UpdateTrackingStateUseCase>())
        assertNotSame(koin.get<CalorieCalculator>(), koin.get<CalorieCalculator>())
        assertNotSame(koin.get<TrackingMetricsUseCase>(), koin.get<TrackingMetricsUseCase>())
        assertNotSame(koin.get<SaveActivityUseCase>(), koin.get<SaveActivityUseCase>())
        assertNotSame(koin.get<ObserveActivitiesUseCase>(), koin.get<ObserveActivitiesUseCase>())
        assertNotSame(koin.get<ObserveStreakUseCase>(), koin.get<ObserveStreakUseCase>())
    }

    @Test
    fun `the current location use case asks the bound location repository`() = runTest {
        assertEquals(location, koin.get<GetCurrentLocationUseCase>().invoke())
    }

    @Test
    fun `the observe use case reads the bound history repository`() = runTest {
        assertEquals(ActivitiesUpdate.Loaded(emptyList()), koin.get<ObserveActivitiesUseCase>().invoke().first())
    }
}
