package dev.roozbahani.trailmetrics.data.location

import com.google.android.gms.location.LocationResult
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.RouteError
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertSame
import kotlin.test.assertTrue

/** [AndroidLocationRepositoryImpl.observeLocationUpdates] on a fake client whose callback the test drives. */
@OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement
@RunWith(RobolectricTestRunner::class) // Location and the Play Services parcelables need the Android framework
@Config(sdk = [35])
class AndroidLocationRepositoryUpdatesTest {

    private val fake = FakeFusedLocationClient()
    private val repo = AndroidLocationRepositoryImpl(fake.client)

    private val unavailable: List<LocationUpdate> = listOf(LocationUpdate.Unavailable(RouteError.LocationUnavailable()))

    // Collects the updates until the returned job is cancelled.
    private fun TestScope.collectUpdates(into: MutableList<LocationUpdate>): Job =
        backgroundScope.launch(UnconfinedTestDispatcher(testScheduler)) { repo.observeLocationUpdates().toList(into) }

    @Test
    fun `a fix with a speed and an accuracy is a Success with both`() = runTest {
        val updates = mutableListOf<LocationUpdate>()
        collectUpdates(updates)

        fake.callbacks.single().onLocationResult(
            LocationResult.create(listOf(location(47.0, 8.0, speed = 3.5f, accuracy = 4.0f)))
        )

        assertEquals(listOf<LocationUpdate>(LocationUpdate.Success(Coordinates(47.0, 8.0), 3.5f, 4.0f)), updates)
    }

    @Test
    fun `a fix with no speed and no accuracy is a Success with neither`() = runTest {
        val updates = mutableListOf<LocationUpdate>()
        collectUpdates(updates)

        fake.callbacks.single().onLocationResult(LocationResult.create(listOf(location(47.0, 8.0))))

        assertEquals(listOf<LocationUpdate>(LocationUpdate.Success(Coordinates(47.0, 8.0), null, null)), updates)
    }

    @Test
    fun `a result with no fix is Unavailable`() = runTest {
        val updates = mutableListOf<LocationUpdate>()
        collectUpdates(updates)

        fake.callbacks.single().onLocationResult(LocationResult.create(emptyList()))

        assertEquals(unavailable, updates)
    }

    @Test
    fun `location turning unavailable is Unavailable, available again sends nothing`() = runTest {
        val updates = mutableListOf<LocationUpdate>()
        collectUpdates(updates)
        val callback = fake.callbacks.single()

        callback.onLocationAvailability(locationAvailability(available = false))
        callback.onLocationAvailability(locationAvailability(available = true))

        assertEquals(unavailable, updates)
    }

    @Test
    fun `updates refused for a missing permission are Unavailable for the permission`() = runTest {
        fake.requestUpdatesThrows = SecurityException("denied")
        val updates = mutableListOf<LocationUpdate>()
        collectUpdates(updates)

        val update = assertIs<LocationUpdate.Unavailable>(updates.single())
        assertIs<RouteError.MissingLocationPermission>(update.reason)
    }

    @Test
    fun `updates refused for anything else are Unavailable with the exception`() = runTest {
        val failure = IllegalStateException("client gone")
        fake.requestUpdatesThrows = failure
        val updates = mutableListOf<LocationUpdate>()
        collectUpdates(updates)

        val expected: List<LocationUpdate> = listOf(LocationUpdate.Unavailable(RouteError.LocationUnavailable(failure)))
        assertEquals(expected, updates)
    }

    @Test
    fun `cancelling the collector removes the same callback it registered`() = runTest {
        val collector = collectUpdates(mutableListOf())
        val registered = fake.callbacks.single()
        assertTrue(fake.removedCallbacks.isEmpty())

        collector.cancel()
        testScheduler.runCurrent()

        assertSame(registered, fake.removedCallbacks.single())
    }
}
