package dev.roozbahani.trailmetrics.data.di

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatPosition
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.usecase.ObserveRepeatPositionUseCase
import dev.roozbahani.trailmetrics.domain.usecase.RepeatRouteUseCase
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.test.runTest
import org.koin.core.Koin
import org.koin.dsl.koinApplication
import org.koin.dsl.module
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class RepeatRouteBindingsTest {

    @Test
    fun `the route that Detail leaves reaches the holder the Route screen reads`() = runTest {
        val koin = koinWithLocation()

        assertTrue(koin.get<RepeatRouteUseCase>()(ACTIVITY))

        assertEquals(ActivityType.Cycling, assertNotNull(koin.get<RepeatRouteRequests>().pending.value).activityType)
    }

    @Test
    fun `the position follows the bound location repository`() = runTest {
        val positions = koinWithLocation().get<ObserveRepeatPositionUseCase>()(LINE).toList()

        assertEquals(listOf(RepeatPosition.Locating, RepeatPosition.Near(LINE.first())), positions)
    }

    private fun koinWithLocation(): Koin = koinApplication {
        modules(
            commonModule,
            useCaseModule,
            routeDraftModule,
            module {
                single<LocationRepository> { AtTheStart }
                // The Android one needs a Context.
                single<Logger> { SilentLogger }
            }
        )
    }.koin

    private object SilentLogger : Logger {
        override fun debug(tag: String, message: String) = Unit
        override fun error(tag: String, message: String) = Unit
    }

    private object AtTheStart : LocationRepository {
        override suspend fun getCurrentLocation(): Result<Coordinates> = Result.success(LINE.first())
        override fun observeLocationUpdates(): Flow<LocationUpdate> =
            flowOf(LocationUpdate.Success(LINE.first(), speedMetersPerSecond = null, accuracyMeters = 5f))
    }

    private companion object {
        val LINE = listOf(Coordinates(47.0, 8.0), Coordinates(47.01, 8.0))
        val ACTIVITY = ActivityRecord(
            id = 1L,
            activityType = ActivityType.Cycling,
            startedAtEpochMillis = 0L,
            endedAtEpochMillis = 1_000L,
            distanceMeters = 0.0,
            durationMillis = 1_000L,
            averageSpeedMetersPerSecond = null,
            calories = null,
            plannedRoutePoints = LINE,
            actualPath = emptyList(),
            snapshotFilePath = null
        )
    }
}
