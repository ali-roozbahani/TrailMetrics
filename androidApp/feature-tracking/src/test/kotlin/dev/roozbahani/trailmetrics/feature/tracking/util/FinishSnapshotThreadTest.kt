package dev.roozbahani.trailmetrics.feature.tracking.util

import android.graphics.Bitmap
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.internal.IGoogleMapDelegate
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.lang.reflect.Method
import java.lang.reflect.Proxy
import java.util.Collections
import java.util.concurrent.Executors
import kotlin.coroutines.CoroutineContext
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/**
 * Which thread [finishSnapshot] calls the map on. The Maps SDK throws on any other than the main one, and Compose's
 * dispatcher, on which the screen calls it, has no `Delay`: a timeout is then told on a thread of kotlinx's own. A test
 * dispatcher has one, so it does not show that; [mapDispatcher] has none, as on a device.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class FinishSnapshotThreadTest {

    @Volatile
    private var mapThread: Thread? = null
    private val executor = Executors.newSingleThreadExecutor { work -> Thread(work).also { mapThread = it } }
    private val mapDispatcher = object : CoroutineDispatcher() {
        override fun dispatch(context: CoroutineContext, block: Runnable) = executor.execute(block)
    }
    private val fakeMap = FakeGoogleMap().apply { drawsTiles = false }

    /** Each call of the map with the thread it came on; coroutines rename a thread in tests, so not by its name. */
    private val calls = Collections.synchronizedList(mutableListOf<Pair<String, Thread>>())
    private val isWaitingForTiles = CompletableDeferred<Unit>()

    @Volatile
    private var tellLoaded: () -> Unit = {}

    @Before
    fun setUp() {
        FakeGoogleMap.installFactories()
        val delegate = GoogleMap::class.java.declaredFields.single { it.type == IGoogleMapDelegate::class.java }
        delegate.isAccessible = true
        val original = delegate.get(fakeMap.map)
        delegate.set(
            fakeMap.map,
            Proxy.newProxyInstance(javaClass.classLoader, arrayOf(IGoogleMapDelegate::class.java)) { _, method, args ->
                calls += method.name to Thread.currentThread()
                if (method.name == "setOnMapLoadedCallback") keepLoadedCallback(method, args?.firstOrNull())
                val answer = method.invoke(original, *args.orEmpty())
                if (method.name == "snapshot") fakeMap.deliverSnapshot(PICTURE)
                answer
            }
        )
    }

    @After
    fun tearDown() {
        FakeGoogleMap.uninstallFactories()
        executor.shutdownNow()
    }

    private fun keepLoadedCallback(method: Method, callback: Any?) {
        if (callback == null) return
        // The callback interface is obfuscated; its only method without a parameter is the call.
        val onLoaded = method.parameterTypes[0].methods.single {
            it.parameterTypes.isEmpty() && it.returnType == Void.TYPE
        }
        tellLoaded = { onLoaded.invoke(callback) }
        isWaitingForTiles.complete(Unit)
    }

    private suspend fun takePicture() = fakeMap.map.finishSnapshot(
        path = listOf(Coordinates(52.0, 13.0), Coordinates(52.1, 13.0)),
        box = IntSize(width = 300, height = 70),
        padding = MapPadding(left = 0, top = 0, right = 0, bottom = 0),
        density = Density(1f),
        drawLimit = 50.milliseconds
    )

    private fun assertOnlyMapThreadUsed() =
        assertEquals(emptyList(), calls.filter { it.second != mapThread }, "calls from another thread")

    @Test
    fun `a map that never draws is called on the caller's thread only, and its picture is taken after the limit`() {
        val picture = runBlocking {
            withTimeout(10.seconds) { CoroutineScope(mapDispatcher).async { takePicture() }.await() }
        }

        assertNotNull(picture)
        assertOnlyMapThreadUsed()
        assertEquals("snapshot", calls.last().first)
        tellLoaded()
        assertEquals(1, fakeMap.snapshotRequests, "a late callback does nothing")
    }

    @Test
    fun `a picture given up from another thread stops listening on the caller's`() {
        runBlocking {
            val picture = CoroutineScope(mapDispatcher).async {
                fakeMap.map.finishSnapshot(
                    path = listOf(Coordinates(52.0, 13.0)),
                    box = IntSize(width = 300, height = 70),
                    padding = MapPadding(left = 0, top = 0, right = 0, bottom = 0),
                    density = Density(1f)
                )
            }
            withTimeout(10.seconds) {
                isWaitingForTiles.await()
                picture.cancelAndJoin()
            }
        }

        assertOnlyMapThreadUsed()
        assertEquals(2, calls.count { it.first == "setOnMapLoadedCallback" }, "it is set and cleared")
        tellLoaded()
        assertTrue(calls.none { it.first == "snapshot" }, "no picture is taken")
    }

    private companion object {
        val PICTURE: Bitmap = Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888)
    }
}
