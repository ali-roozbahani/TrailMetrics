package dev.roozbahani.trailmetrics.core.map

import android.content.Context
import android.os.Bundle
import android.view.ContextThemeWrapper
import android.view.View
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import com.google.android.gms.maps.GoogleMapOptions
import com.google.android.gms.maps.MapView
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.shadow.api.Shadow
import org.robolectric.shadows.ShadowViewGroup
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotSame
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/** The keeper alone, called as `GoogleMap` calls it; with the Route screen on it: `KeptRouteMapTest`. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], shadows = [ShadowMapViewLife::class])
class MapKeeperTest {

    private val activity = Robolectric.buildActivity(ComponentActivity::class.java).setup().get()
    private val keeper = MapKeeper()

    private val MapView.life: ShadowMapViewLife
        get() = Shadow.extract(this)

    /** A visit begins: `GoogleMap` asks for a view and creates it. */
    private fun enter(context: Context = activity): MapView =
        keeper.viewFor(context, GoogleMapOptions()).apply { onCreate(null) }

    @Test
    fun `the next visit gets the same view, created once and out of its old parent`() {
        val first = enter()
        FrameLayout(activity).addView(first)
        first.onDestroy()

        val second = enter()

        assertSame(first, second)
        assertNull(second.parent)
        assertEquals(1, second.life.creations)
        assertFalse(second.life.isDestroyed)
    }

    @Test
    fun `the attach listeners of an earlier visit are not called in the next one`() {
        val calls = mutableListOf<String>()
        enter().apply {
            val removed = attachListener { calls += "removed" }
            addOnAttachStateChangeListener(removed)
            removeOnAttachStateChangeListener(removed)
            addOnAttachStateChangeListener(attachListener { calls += "first visit" })
            onDestroy()
        }

        val second = enter()
        second.addOnAttachStateChangeListener(attachListener { calls += "second visit" })
        activity.setContentView(second)

        assertEquals(listOf("second visit"), calls)
    }

    @Test
    fun `a visit that begins before the last one ended gets a map of its own, which goes with it`() {
        val leaving = enter()

        val entering = enter()

        assertNotSame(leaving, entering)
        entering.onDestroy()
        assertTrue(entering.life.isDestroyed)
        assertFalse(leaving.life.isDestroyed)
    }

    @Test
    fun `a visit in another context gets a new map, and the old one is destroyed`() {
        val old = enter().apply { onDestroy() }

        val new = enter(ContextThemeWrapper(activity, 0))

        assertTrue(old.life.isDestroyed)
        assertFalse(new.life.isDestroyed)
    }

    @Test
    fun `a released map is destroyed at once when it is away, and at the end of its visit when it is not`() {
        val away = enter().apply { onDestroy() }
        keeper.release()
        assertTrue(away.life.isDestroyed, "away")

        val shown = enter()
        keeper.release()
        assertFalse(shown.life.isDestroyed, "shown")
        shown.onDestroy()
        assertTrue(shown.life.isDestroyed, "at the end of its visit")
    }

    @Test
    fun `the camera history stays with the kept map, and a new map starts a new one`() {
        val history = keeper.cameraHistory()
        enter().onDestroy()

        assertSame(history, keeper.cameraHistory(), "the map was kept")

        keeper.release()
        assertNotSame(history, keeper.cameraHistory(), "the map was let go")
    }

    private fun attachListener(onAttached: () -> Unit) = object : View.OnAttachStateChangeListener {
        override fun onViewAttachedToWindow(view: View) = onAttached()
        override fun onViewDetachedFromWindow(view: View) = Unit
    }
}

/** What the keeper lets through to the SDK's `MapView`, which cannot run on the JVM. */
@Implements(MapView::class)
class ShadowMapViewLife : ShadowViewGroup() {
    var creations = 0
        private set
    var isDestroyed = false
        private set

    @Implementation
    fun onCreate(@Suppress("UNUSED_PARAMETER") savedInstanceState: Bundle?) {
        creations++
    }

    @Implementation
    fun onDestroy() {
        isDestroyed = true
    }
}
