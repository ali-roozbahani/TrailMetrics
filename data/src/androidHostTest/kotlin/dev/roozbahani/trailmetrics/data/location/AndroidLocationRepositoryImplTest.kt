package dev.roozbahani.trailmetrics.data.location

import android.location.Location
import android.os.Looper
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationResult
import com.google.android.gms.tasks.TaskCompletionSource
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
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.IOException
import java.lang.reflect.Proxy
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

@OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class AndroidLocationRepositoryImplTest {

    // The client is an interface with dozens of members; only getCurrentLocation is answered. Its task
    // never completes, so the call stays suspended until the test cancels the caller.
    private val pendingClient = Proxy.newProxyInstance(
        FusedLocationProviderClient::class.java.classLoader,
        arrayOf(FusedLocationProviderClient::class.java)
    ) { _, method, _ ->
        check(method.name == "getCurrentLocation") { "unexpected call: ${method.name}" }
        TaskCompletionSource<Location>().task
    } as FusedLocationProviderClient

    private val fake = FakeFusedLocationClient()
    private val repo = AndroidLocationRepositoryImpl(fake.client)

    @Test
    fun `getCurrentLocation rethrows when its caller is cancelled instead of returning a Result`() = runTest {
        val repo = AndroidLocationRepositoryImpl(pendingClient)
        var returned: Result<Coordinates>? = null

        val caller = launch { returned = repo.getCurrentLocation() }
        testScheduler.runCurrent()
        assertTrue(caller.isActive)

        caller.cancel()
        caller.join()

        assertNull(returned)
    }

    // The task's listeners run on the main thread: its queue runs them, then the resumed caller runs.
    private fun TestScope.currentLocationAfter(complete: () -> Unit): Result<Coordinates>? {
        var returned: Result<Coordinates>? = null
        launch { returned = repo.getCurrentLocation() }
        testScheduler.runCurrent()
        complete()
        shadowOf(Looper.getMainLooper()).idle()
        testScheduler.runCurrent()
        return returned
    }

    @Test
    fun `getCurrentLocation returns the coordinates of the fix`() = runTest {
        val result = currentLocationAfter { fake.currentLocation.setResult(location(47.37, 8.54)) }

        assertEquals(Result.success(Coordinates(47.37, 8.54)), result)
    }

    @Test
    fun `getCurrentLocation with no fix is LocationUnavailable`() = runTest {
        val result = currentLocationAfter { fake.currentLocation.setResult(null) }

        assertEquals(RouteError.LocationUnavailable(), result?.exceptionOrNull())
    }

    @Test
    fun `a failed current location task is LocationUnavailable with its cause`() = runTest {
        val cause = IOException("no provider")

        val result = currentLocationAfter { fake.currentLocation.setException(cause) }

        val error = assertIs<RouteError.LocationUnavailable>(result?.exceptionOrNull())
        // Resumed with an exception, a coroutine may hand back a copy of it (stack-trace recovery): not the same object.
        val ex = assertIs<IOException>(error.ex)
        assertEquals(cause.message, ex.message)
    }

    @Test
    fun `a failed current location task for a missing permission is MissingLocationPermission`() = runTest {
        val result = currentLocationAfter { fake.currentLocation.setException(SecurityException("denied")) }

        assertIs<RouteError.MissingLocationPermission>(result?.exceptionOrNull())
    }

    @Test
    fun `getCurrentLocation refused for a missing permission is MissingLocationPermission`() = runTest {
        fake.currentLocationThrows = SecurityException("denied")

        assertIs<RouteError.MissingLocationPermission>(repo.getCurrentLocation().exceptionOrNull())
    }

    @Test
    fun `getCurrentLocation that throws anything else is LocationUnavailable with the exception`() = runTest {
        val failure = IllegalStateException("client gone")
        fake.currentLocationThrows = failure

        val error = assertIs<RouteError.LocationUnavailable>(repo.getCurrentLocation().exceptionOrNull())
        assertSame(failure, error.ex)
    }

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

        assertEquals(listOf<LocationUpdate>(LocationUpdate.Unavailable(RouteError.LocationUnavailable())), updates)
    }

    @Test
    fun `location turning unavailable is Unavailable, available again sends nothing`() = runTest {
        val updates = mutableListOf<LocationUpdate>()
        collectUpdates(updates)
        val callback = fake.callbacks.single()

        callback.onLocationAvailability(locationAvailability(available = false))
        callback.onLocationAvailability(locationAvailability(available = true))

        assertEquals(listOf<LocationUpdate>(LocationUpdate.Unavailable(RouteError.LocationUnavailable())), updates)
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

        assertEquals(listOf<LocationUpdate>(LocationUpdate.Unavailable(RouteError.LocationUnavailable(failure))), updates)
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
