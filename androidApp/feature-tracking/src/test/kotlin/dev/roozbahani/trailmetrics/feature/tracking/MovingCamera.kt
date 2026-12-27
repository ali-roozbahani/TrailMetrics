package dev.roozbahani.trailmetrics.feature.tracking

import android.content.res.Resources
import com.google.android.gms.dynamic.IObjectWrapper
import com.google.android.gms.dynamic.ObjectWrapper
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.internal.ICameraUpdateFactoryDelegate
import com.google.android.gms.maps.internal.IGoogleMapDelegate
import com.google.android.gms.maps.internal.IUiSettingsDelegate
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.LatLngBounds
import com.google.android.gms.maps.model.MarkerOptions
import dev.roozbahani.trailmetrics.core.map.MAP_WORLD_SIZE_DP
import dev.roozbahani.trailmetrics.core.map.MapWorldPoint
import dev.roozbahani.trailmetrics.core.map.toMapWorldPoint
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import java.lang.reflect.InvocationHandler
import java.lang.reflect.Method
import java.lang.reflect.Proxy
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.roundToLong
import kotlin.math.sin

/** What a camera update of the app makes of the camera before it. */
private class CameraChange(val from: (CameraPosition) -> CameraPosition)

/** A move the app asked the map for, and the camera it led to. */
data class CameraMove(val position: CameraPosition, val isAnimated: Boolean)

/**
 * Gives [fakeMap] a camera that moves, which [FakeGoogleMap] alone does not have: an update of the app sets [position],
 * an animated one at once, and the map's camera listeners hear of it and of each move by hand as on a device. Create
 * it after [FakeGoogleMap.installFactories]; `FakeGoogleMap.uninstallFactories` undoes it.
 *
 * As the SDK does (measured on the emulator, `TrackingMapViewSwitchTest`), it takes the way from an asked target to the
 * middle of the map from the view and the padding before the move, and a new padding gives the map another target.
 * It does not lower the tilt at a low zoom, as the SDK does below 14.7 for the app's 55 degrees.
 */
class MovingCamera(private val fakeMap: FakeGoogleMap) {

    /** The view, on the point in the middle of the whole map: that is what a new padding leaves as it is. */
    private var middle: CameraPosition? = null
    private val listeners = mutableMapOf<String, (Array<Any>) -> Unit>()

    /** Before the first move the camera the map was created with. */
    val position: CameraPosition
        get() = middle?.let { it.aimedAt(it.target.toMapWorldPoint().plus(targetFromMiddle(it), it.zoom)) }
            ?: fakeMap.createdWithCamera
            ?: CameraPosition.fromLatLngZoom(LatLng(0.0, 0.0), 0f)

    /** Set for a map whose target stays what it was asked for under any padding, which the SDK's does not. */
    var ignoresPadding = false

    /** Set for a map whose animated moves take their time, as the SDK's do: none arrives while the test looks. */
    var holdsAnimations = false

    /** The app's moves, in order. */
    val moves = mutableListOf<CameraMove>()

    /** The options of each marker added to the map, in order. */
    val markers = mutableListOf<MarkerOptions>()

    /** Runs when the map is asked for its picture, before it takes it. */
    var onSnapshot: () -> Unit = {}

    /** What the app set on the map's `UiSettings` last, by the setter's name. */
    val settings = mutableMapOf<String, Any?>()

    init {
        CameraUpdateFactory.zza(
            proxy(ICameraUpdateFactoryDelegate::class.java) { _, method, args ->
                ObjectWrapper.wrap(update(method, args))
            }
        )
        val delegate = GoogleMap::class.java.declaredFields.single { it.type == IGoogleMapDelegate::class.java }
        delegate.isAccessible = true
        val original = delegate.get(fakeMap.map)
        val uiSettings = proxy(IUiSettingsDelegate::class.java) { _, method, args ->
            settings[method.name] = args?.firstOrNull()
            null
        }
        delegate.set(
            fakeMap.map,
            proxy(IGoogleMapDelegate::class.java) { _, method, args ->
                when (method.name) {
                    "getCameraPosition" -> position
                    "getUiSettings" -> uiSettings
                    "moveCamera" -> moveByApp(args, isAnimated = false)
                    "animateCamera", "animateCameraWithCallback", "animateCameraWithDurationAndCallback" ->
                        moveByApp(args, isAnimated = true)
                    in LISTENERS -> listen(method, args?.firstOrNull())
                    "addMarker" -> {
                        markers += args?.first() as MarkerOptions
                        method.invoke(original, *args)
                    }
                    "snapshot" -> {
                        onSnapshot()
                        method.invoke(original, *args.orEmpty())
                    }
                    else -> method.invoke(original, *args.orEmpty())
                }
            }
        )
    }

    fun startByHand() = tell(STARTED, GoogleMap.OnCameraMoveStartedListener.REASON_GESTURE)

    fun moveByHandTo(position: CameraPosition) {
        look(position, targetFromMiddle(position))
        tell(MOVE)
    }

    /** The end of a gesture, its fling included. */
    fun comeToRest() = tell(IDLE)

    private fun moveByApp(args: Array<out Any?>?, isAnimated: Boolean): Any? {
        val update = ObjectWrapper.unwrap<CameraChange>(args?.first() as IObjectWrapper)
        if (isAnimated && holdsAnimations) return null
        val target = update.from(position)
        look(target, targetFromMiddle(position))
        moves += CameraMove(position, isAnimated)
        tell(STARTED, GoogleMap.OnCameraMoveStartedListener.REASON_DEVELOPER_ANIMATION)
        tell(MOVE)
        tell(IDLE)
        return null
    }

    private fun look(at: CameraPosition, targetFromMiddle: Pair<Double, Double>) {
        val (east, south) = targetFromMiddle
        middle = CameraPosition(
            at.target.toMapWorldPoint().plus(-east to -south, at.zoom).toLatLng(), at.zoom, at.tilt, at.bearing
        )
    }

    /** In pixels on the ground at the zoom of [view]. */
    private fun targetFromMiddle(view: CameraPosition): Pair<Double, Double> {
        // Left, top, right and bottom.
        val padding = fakeMap.padding?.takeUnless { ignoresPadding } ?: return 0.0 to 0.0
        val sideways = (padding[0] - padding[2]) / 2.0
        val towardsEye = (padding[1] - padding[3]) / 2.0 / cos(Math.toRadians(view.tilt.toDouble()))
        val bearing = Math.toRadians(view.bearing.toDouble())
        val east = sideways * cos(bearing) - towardsEye * sin(bearing)
        val south = sideways * sin(bearing) + towardsEye * cos(bearing)
        return east to south
    }

    private fun MapWorldPoint.plus(way: Pair<Double, Double>, zoom: Float): MapWorldPoint {
        val worldSize = MAP_WORLD_SIZE_DP * Resources.getSystem().displayMetrics.density * 2.0.pow(zoom.toDouble())
        return MapWorldPoint(x + way.first / worldSize, y + way.second / worldSize)
    }

    /** To the centimetre, so that a target is again the one that was asked for. */
    private fun CameraPosition.aimedAt(point: MapWorldPoint): CameraPosition {
        val exact = point.toLatLng()
        return CameraPosition(LatLng(rounded(exact.latitude), rounded(exact.longitude)), zoom, tilt, bearing)
    }

    private fun rounded(degrees: Double) = (degrees * PER_DEGREE).roundToLong() / PER_DEGREE

    private fun update(method: Method, args: Array<out Any?>?) = CameraChange { from ->
        val to = CameraPosition.builder(from)
        when (val first = args?.firstOrNull()) {
            is CameraPosition -> first
            is LatLng -> to.target(first).build()
            is LatLngBounds -> to.target(first.center).zoom(FITTED_ZOOM).build()
            is Float -> if (method.name == "zoomTo") to.zoom(first).build() else from
            else -> from
        }
    }

    private fun listen(method: Method, listener: Any?): Any? {
        // The listener interfaces are obfuscated; each has one method of its own.
        val call = method.parameterTypes[0].declaredMethods.single()
        if (listener == null) {
            listeners -= method.name
        } else {
            listeners[method.name] = { call.invoke(listener, *it) }
        }
        return null
    }

    private fun tell(listener: String, vararg args: Any) {
        listeners[listener]?.invoke(arrayOf(*args))
    }

    private fun <T : Any> proxy(type: Class<T>, handler: InvocationHandler): T =
        checkNotNull(type.cast(Proxy.newProxyInstance(type.classLoader, arrayOf(type), handler)))

    companion object {
        /** The zoom of a camera that the SDK, not the app, fitted to bounds. */
        const val FITTED_ZOOM = 9f

        private const val PER_DEGREE = 1e7
        private const val STARTED = "setOnCameraMoveStartedListener"
        private const val MOVE = "setOnCameraMoveListener"
        private const val IDLE = "setOnCameraIdleListener"
        private val LISTENERS = setOf(STARTED, MOVE, IDLE)
    }
}
