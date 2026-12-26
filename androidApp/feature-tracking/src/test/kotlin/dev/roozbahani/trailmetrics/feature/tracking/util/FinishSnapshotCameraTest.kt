package dev.roozbahani.trailmetrics.feature.tracking.util

import androidx.compose.ui.unit.IntSize
import com.google.android.gms.dynamic.IObjectWrapper
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.internal.ICameraUpdateFactoryDelegate
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.lang.reflect.Proxy
import kotlin.test.assertEquals

/** The camera updates of [finishSnapshot] on a map with a padding, whose picture shows the whole map. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class FinishSnapshotCameraTest {

    private val fakeMap = FakeGoogleMap()
    private val updates = mutableListOf<Pair<String, List<Any?>>>()

    @Before
    fun setUp() {
        CameraUpdateFactory.zza(
            proxy(ICameraUpdateFactoryDelegate::class.java) { name, args ->
                updates += name to args.toList()
                proxy(IObjectWrapper::class.java) { _, _ -> null }
            }
        )
    }

    @After
    fun tearDown() = FakeGoogleMap.uninstallFactories()

    @Test
    fun `the path is fitted into the box and then moved from the free part's centre to the picture's`() = runTest {
        val job = launch {
            fakeMap.map.finishSnapshot(
                path = listOf(Coordinates(52.0, 13.0), Coordinates(52.1, 13.0)),
                box = IntSize(width = 300, height = 70),
                padding = MapPadding(left = 10, top = 200, right = 30, bottom = 100)
            )
        }
        testScheduler.runCurrent()

        val (fit, scroll) = updates
        assertEquals("newLatLngBoundsWithSize", fit.first)
        // The SDK takes the padding off this size, which leaves the box.
        assertEquals(listOf<Any?>(340, 370, 0), fit.second.drop(1))
        // The free part's centre is 10 px left of the map's and 50 px under it; a camera moved down shows more below.
        assertEquals("scrollBy" to listOf<Any?>(-10f, 50f), scroll)
        assertEquals(1, fakeMap.snapshotRequests)
        job.cancel()
    }

    private fun <T : Any> proxy(type: Class<T>, answer: (String, Array<out Any?>) -> Any?): T = checkNotNull(
        type.cast(
            Proxy.newProxyInstance(type.classLoader, arrayOf(type)) { _, method, args ->
                answer(method.name, args.orEmpty())
            }
        )
    )
}
