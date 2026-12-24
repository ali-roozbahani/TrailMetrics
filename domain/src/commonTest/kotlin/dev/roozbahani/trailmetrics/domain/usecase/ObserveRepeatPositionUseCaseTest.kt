package dev.roozbahani.trailmetrics.domain.usecase

import dev.roozbahani.trailmetrics.domain.fakes.FakeLocationRepository
import dev.roozbahani.trailmetrics.domain.fakes.FakeLogger
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.route.RepeatPosition
import dev.roozbahani.trailmetrics.domain.util.distanceTo
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class ObserveRepeatPositionUseCaseTest {

    private val logger = FakeLogger()

    @Test
    fun `at most 200 m from the line is near farther is too far`() = runTest {
        // Along the equator a degree of latitude is a whole number of metres to compute with.
        val near = Coordinates(METERS_199_9, 0.05)
        val far = Coordinates(METERS_200_1, 0.05)
        assertTrue(near.distanceTo(Coordinates(0.0, 0.05)) in 199.8..200.0)
        assertTrue(far.distanceTo(Coordinates(0.0, 0.05)) in 200.0..200.2)

        assertEquals(
            listOf(RepeatPosition.Locating, RepeatPosition.Near(near), RepeatPosition.TooFar(far)),
            positions(flowOf(fix(near), fix(far)))
        )
    }

    @Test
    fun `a missing fix keeps the last position`() = runTest {
        val unavailable = LocationUpdate.Unavailable(RouteError.LocationUnavailable())

        assertEquals(
            listOf(RepeatPosition.Locating, RepeatPosition.Near(LINE.first())),
            positions(flowOf(unavailable, fix(LINE.first()), unavailable))
        )
    }

    @Test
    fun `without the permission the position is unknown and not too far`() = runTest {
        assertEquals(
            listOf(RepeatPosition.Locating, RepeatPosition.PermissionOff),
            positions(flowOf(LocationUpdate.Unavailable(RouteError.MissingLocationPermission())))
        )
    }

    @Test
    fun `a stream that breaks ends in locating and is logged without its message`() = runTest {
        val broken = flow {
            emit(fix(LINE.first()))
            error("at 47.0, 8.0")
        }

        assertEquals(
            listOf(RepeatPosition.Locating, RepeatPosition.Near(LINE.first()), RepeatPosition.Locating),
            positions(broken)
        )
        assertEquals(1, logger.loggedErrors.size)
        assertTrue("47.0" !in logger.loggedErrors.single().second)
    }

    private suspend fun TestScope.positions(updates: Flow<LocationUpdate>): List<RepeatPosition> =
        ObserveRepeatPositionUseCase(
            FakeLocationRepository(updates),
            logger,
            StandardTestDispatcher(testScheduler)
        )(LINE).toList()

    private fun fix(coordinates: Coordinates) =
        LocationUpdate.Success(coordinates, speedMetersPerSecond = null, accuracyMeters = 5f)

    private companion object {
        val LINE = listOf(Coordinates(0.0, 0.0), Coordinates(0.0, 0.1))
        const val METERS_199_9 = 0.0017977
        const val METERS_200_1 = 0.0017995
    }
}
