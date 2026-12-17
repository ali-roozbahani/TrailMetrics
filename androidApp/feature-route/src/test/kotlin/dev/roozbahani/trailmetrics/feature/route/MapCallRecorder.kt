package dev.roozbahani.trailmetrics.feature.route

import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.internal.IGoogleMapDelegate
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.PolylineOptions
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Proxy

/**
 * Keeps what a screen hands a [FakeGoogleMap] beyond the fake's own records: the full options of each line it adds
 * (width and pattern too), and the map's click and long-click listeners, which a test calls as the SDK would on a tap
 * or a long press.
 *
 * It puts itself between the [GoogleMap] and the fake's delegate, which every call still reaches: attach it before
 * the map is composed.
 */
class MapCallRecorder private constructor() {

    /** The options of each `addPolyline` call, in call order. */
    val polylineOptions = mutableListOf<PolylineOptions>()

    private var clickListener: Any? = null
    private var longClickListener: Any? = null

    /** What the SDK does on a tap at [latLng]: calls the click listener, if the screen set one. */
    fun tap(latLng: LatLng) = deliver(clickListener, latLng)

    /** What the SDK does on a long press at [latLng]: calls the long-click listener, if the screen set one. */
    fun longPress(latLng: LatLng) = deliver(longClickListener, latLng)

    private fun deliver(listener: Any?, latLng: LatLng) {
        if (listener == null) return
        // The listener interfaces are obfuscated; each has one method that takes the point.
        // Its class is not public, so the method is made accessible.
        val onPoint = listener.javaClass.methods.single { it.parameterTypes.contentEquals(arrayOf(LatLng::class.java)) }
        onPoint.isAccessible = true
        onPoint.invoke(listener, latLng)
    }

    companion object {
        fun attachTo(fakeMap: FakeGoogleMap): MapCallRecorder {
            val recorder = MapCallRecorder()
            val field = GoogleMap::class.java.declaredFields.single { it.type == IGoogleMapDelegate::class.java }
            field.isAccessible = true
            val delegate = field.get(fakeMap.map)
            val recording = Proxy.newProxyInstance(
                IGoogleMapDelegate::class.java.classLoader,
                arrayOf(IGoogleMapDelegate::class.java)
            ) { _, method, args ->
                when (method.name) {
                    "addPolyline" -> recorder.polylineOptions += args?.firstOrNull() as PolylineOptions
                    "setOnMapClickListener" -> recorder.clickListener = args?.firstOrNull()
                    "setOnMapLongClickListener" -> recorder.longClickListener = args?.firstOrNull()
                }
                try {
                    method.invoke(delegate, *args.orEmpty())
                } catch (e: InvocationTargetException) {
                    throw e.targetException
                }
            }
            field.set(fakeMap.map, recording)
            return recorder
        }
    }
}
