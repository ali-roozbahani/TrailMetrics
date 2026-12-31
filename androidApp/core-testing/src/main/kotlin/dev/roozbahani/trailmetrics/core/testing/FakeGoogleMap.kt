package dev.roozbahani.trailmetrics.core.testing

import android.content.Context
import android.graphics.Bitmap
import android.os.Bundle
import com.google.android.gms.dynamic.IObjectWrapper
import com.google.android.gms.dynamic.ObjectWrapper
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.GoogleMapOptions
import com.google.android.gms.maps.MapView
import com.google.android.gms.maps.OnMapReadyCallback
import com.google.android.gms.maps.internal.ICameraUpdateFactoryDelegate
import com.google.android.gms.maps.internal.IGoogleMapDelegate
import com.google.android.gms.maps.internal.IUiSettingsDelegate
import com.google.android.gms.maps.model.BitmapDescriptorFactory
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.LatLngBounds
import com.google.android.gms.maps.model.MarkerOptions
import com.google.android.gms.maps.model.PolylineOptions
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.annotation.RealObject
import org.robolectric.shadow.api.Shadow
import org.robolectric.shadows.ShadowViewGroup
import org.robolectric.util.ReflectionHelpers.ClassParameter
import java.lang.reflect.Method
import java.lang.reflect.Proxy

/**
 * A real [GoogleMap] over a fake delegate, for the Maps SDK that cannot run on the JVM.
 *
 * The Maps SDK talks to its implementation through `IInterface` delegates that Google Play
 * services normally provides. Here every delegate is a [Proxy] that does nothing and returns a
 * default (`0`, `false`, `null`, a [CameraPosition], or another such proxy for an interface), except
 * `snapshot`, whose callback is kept (and counted in [snapshotRequests]) until the test delivers it
 * with [deliverSnapshot]. That is the asynchronous part of `GoogleMap.snapshot { }` on a device.
 *
 * It also keeps what a theme changes on a shown map: [mapColorScheme], the colors of [polylines] and the icons of
 * [markers]; and what a screen lays out on it: its [padding], whether it shows the SDK's [zoomControlsEnabled], its
 * location dot ([myLocationEnabled]) and its buildings ([buildingsEnabled]). [tap] taps a marker as a user does.
 * [createdWithCamera] is what the map shows before a screen can move it; [cameraFits], [cameraPositions] and
 * [cameraPointZooms] are the camera updates a screen built while this map was [current].
 * [views] has the life of each `MapView` that was made while this map was [current].
 * An icon has pixels only in a test class with `@GraphicsMode(GraphicsMode.Mode.NATIVE)`.
 */
class FakeGoogleMap {

    /** Each pending request: the SDK's callback object and its Bitmap method (from the callback interface). */
    private val pendingSnapshots = mutableListOf<Pair<Any, Method>>()

    /** How many `snapshot` calls the map received, delivered or not. */
    var snapshotRequests: Int = 0
        private set

    /** How many `snapshot` calls are still waiting for [deliverSnapshot]. */
    val pendingSnapshotCount: Int
        get() = pendingSnapshots.size

    /** The points of each `addPolyline` call, in call order (a recomposition that rebuilds a line adds again). */
    val polylinePoints: MutableList<List<LatLng>> = mutableListOf()

    /** The lines added to the map, in order, with the color each has now. */
    val polylines = mutableListOf<FakePolyline>()

    /** The markers added to the map, in order, with the icon, position and rotation each has now, removed ones too. */
    val markers = mutableListOf<FakeMarker>()

    /** The map's `MapColorScheme`; null until something sets it. */
    var mapColorScheme: Int? = null
        private set

    /** The camera in the options the `MapView` was created with; null when they name none (the SDK shows the world). */
    var createdWithCamera: CameraPosition? = null
        internal set

    /** Whether the map shows its buildings; null until something sets it. */
    var buildingsEnabled: Boolean? = null
        private set

    /** How often the camera was moved or animated. */
    var cameraMoves: Int = 0
        private set

    /** Each camera update built to fit bounds in a given size (`newLatLngBounds`), in call order. */
    val cameraFits = mutableListOf<CameraFit>()

    /** The position of each camera update built from one (`newCameraPosition`), in call order. */
    val cameraPositions = mutableListOf<CameraPosition>()

    /** The zoom of each camera update built for one point (`newLatLngZoom`), in call order. */
    val cameraPointZooms = mutableListOf<Pair<LatLng, Float>>()

    /** The map's last padding in pixels, as `setPadding` takes it (left, top, right, bottom); null until it is set. */
    var padding: List<Int>? = null
        private set

    /** Whether the SDK's own zoom controls are shown; null until something sets it. */
    var zoomControlsEnabled: Boolean? = null
        private set

    /** Whether the SDK's dot at the current location is shown; null until something sets it. */
    var myLocationEnabled: Boolean? = null
        private set

    /** The `MapView`s a screen made, in order. */
    val views = mutableListOf<MapViewLife>()

    private val uiSettings: IUiSettingsDelegate = fakeDelegate(IUiSettingsDelegate::class.java) { method, args ->
        if (method.name == "setZoomControlsEnabled") zoomControlsEnabled = args?.firstOrNull() as Boolean
        null
    }

    val map: GoogleMap = GoogleMap(
        fakeDelegate(IGoogleMapDelegate::class.java) { method, args ->
            when (method.name) {
                "addPolyline" -> addPolyline(method, args?.firstOrNull() as PolylineOptions)
                "addMarker" -> addMarker(method, args?.firstOrNull() as MarkerOptions)
                "setMapColorScheme" -> mapColorScheme = args?.firstOrNull() as Int
                "setBuildingsEnabled" -> buildingsEnabled = args?.firstOrNull() as Boolean
                "setPadding" -> padding = args?.map { it as Int }
                "setOnMarkerClickListener" -> onMarkerTap = markerTap(method, args?.firstOrNull())
                "setMyLocationEnabled" -> myLocationEnabled = args?.firstOrNull() as Boolean
                "getUiSettings" -> uiSettings
                "moveCamera", "animateCamera", "animateCameraWithCallback", "animateCameraWithDurationAndCallback" ->
                    cameraMoves++
                "snapshot" -> keepSnapshotRequest(method, args?.firstOrNull())
                "getCameraPosition" -> CameraPosition.fromLatLngZoom(LatLng(0.0, 0.0), cameraZoom)
                "getMinZoomLevel" -> MIN_ZOOM
                "getMaxZoomLevel" -> MAX_ZOOM
                "setOnMapLoadedCallback" -> setLoadedCallback(method, args?.firstOrNull())
                else -> null
            }
        }
    )

    /** Whether the map draws its tiles; false is a map without a network, whose loaded callback never comes. */
    var drawsTiles: Boolean = true

    /** The zoom the map says it has, whatever the camera updates asked for. */
    var cameraZoom: Float = 0f

    /** The zoom of each `zoomTo`, in call order. */
    val cameraZooms = mutableListOf<Float>()

    private fun setLoadedCallback(method: Method, callback: Any?) {
        if (callback == null || !drawsTiles) return
        // The callback interface is obfuscated; its only method without a parameter is the call.
        method.parameterTypes[0].methods.single { it.parameterTypes.isEmpty() && it.returnType == Void.TYPE }
            .invoke(callback)
    }

    private fun recordCameraUpdate(name: String, args: Array<out Any?>) {
        when (name) {
            "newLatLngBoundsWithSize" -> cameraFits += CameraFit(
                bounds = args[0] as LatLngBounds,
                width = args[1] as Int,
                height = args[2] as Int,
                padding = args[3] as Int
            )
            "zoomTo" -> cameraZooms += args[0] as Float
            "newCameraPosition" -> cameraPositions += args[0] as CameraPosition
            "newLatLngZoom" -> cameraPointZooms += (args[0] as LatLng) to (args[1] as Float)
        }
    }

    private fun addPolyline(method: Method, options: PolylineOptions): Any {
        polylinePoints += options.points
        val polyline = FakePolyline(options.color, options.zIndex, options.width)
        polylines += polyline
        return fakeDelegate(method.returnType) { setter, args ->
            when (setter.name) {
                SET_POLYLINE_COLOR -> polyline.color = args?.firstOrNull() as Int
                SET_POLYLINE_WIDTH -> {
                    polyline.width = args?.firstOrNull() as Float
                    polyline.widthChanges++
                }
            }
            null
        }
    }

    private fun addMarker(method: Method, options: MarkerOptions): Any {
        val marker = FakeMarker(options.title, options.icon?.let { bitmapOf(it.zza()) }, options.position)
        marker.rotation = options.rotation
        marker.isFlat = options.isFlat
        marker.zIndex = options.zIndex
        markers += marker
        val delegate: Any = fakeDelegate(method.returnType) { called, args ->
            when (called.name) {
                SET_MARKER_ICON -> marker.icon = bitmapOf(args?.firstOrNull())
                SET_MARKER_POSITION -> marker.position = args?.firstOrNull() as LatLng
                SET_MARKER_ROTATION -> marker.rotation = args?.firstOrNull() as Float
                SET_MARKER_FLAT -> marker.isFlat = args?.firstOrNull() as Boolean
                REMOVE_MARKER -> marker.isOnMap = false
            }
            // Marker.equals asks its delegate whether the other marker's is the same one.
            if (called.returnType == java.lang.Boolean.TYPE) args?.firstOrNull() === marker.delegate else null
        }
        marker.delegate = delegate
        return delegate
    }

    private var onMarkerTap: ((Any?) -> Boolean)? = null

    private fun markerTap(method: Method, listener: Any?): ((Any?) -> Boolean)? {
        if (listener == null) return null
        // The listener interface is obfuscated; its only method that answers a Boolean is the tap.
        val onTap = method.parameterTypes[0].methods.single { it.returnType == java.lang.Boolean.TYPE }
        return { marker -> onTap.invoke(listener, marker) as Boolean }
    }

    /** Taps [marker]; true when the screen handled the tap, else the SDK opens the info window and moves the camera. */
    fun tap(marker: FakeMarker): Boolean =
        checkNotNull(onMarkerTap) { "nothing listens to taps on markers" }(marker.delegate)

    private fun keepSnapshotRequest(method: Method, callback: Any?) {
        snapshotRequests++
        // The callback interface is obfuscated; its only Bitmap method delivers the snapshot.
        val onSnapshotReady = method.parameterTypes[0].methods.single {
            it.parameterTypes.contentEquals(arrayOf(Bitmap::class.java))
        }
        pendingSnapshots += checkNotNull(callback) { "snapshot without a callback" } to onSnapshotReady
    }

    /** Calls back the oldest pending snapshot request with [bitmap], as the SDK does once it has drawn the map. */
    fun deliverSnapshot(bitmap: Bitmap?) {
        check(pendingSnapshots.isNotEmpty()) { "no pending snapshot request" }
        val (callback, onSnapshotReady) = pendingSnapshots.removeAt(0)
        onSnapshotReady.invoke(callback, bitmap)
    }

    companion object {
        /** The range of zooms the map says it has. */
        const val MIN_ZOOM = 2f
        const val MAX_ZOOM = 21f

        /** The map the next [ShadowMapView.getMapAsync] hands out; set by a test before it composes the screen. */
        var current: FakeGoogleMap? = null

        /** The bitmap that [installFactories]' descriptor factory wrapped, or null for any other descriptor. */
        private fun bitmapOf(wrapper: Any?): Bitmap? =
            (wrapper as? IObjectWrapper)?.let { ObjectWrapper.unwrap<Any?>(it) } as? Bitmap

        // The delegates' setters have obfuscated names, which differ between SDK versions: each is found by calling the
        // public setter it stands behind.
        private val SET_POLYLINE_COLOR: String by lazy {
            delegateMethodCalledBy("addPolyline") { it.addPolyline(PolylineOptions()).color = 0 }
        }
        private val SET_POLYLINE_WIDTH: String by lazy {
            delegateMethodCalledBy("addPolyline") { it.addPolyline(PolylineOptions()).width = 1f }
        }
        private val SET_MARKER_ICON: String by lazy {
            delegateMethodCalledBy("addMarker") {
                checkNotNull(it.addMarker(MarkerOptions().position(LatLng(0.0, 0.0)))) { "no marker" }.setIcon(null)
            }
        }

        private val SET_MARKER_POSITION: String by lazy {
            delegateMethodCalledBy("addMarker") {
                checkNotNull(it.addMarker(MarkerOptions().position(LatLng(0.0, 0.0)))) { "no marker" }.position =
                    LatLng(1.0, 1.0)
            }
        }
        private val SET_MARKER_ROTATION: String by lazy {
            delegateMethodCalledBy("addMarker") {
                checkNotNull(it.addMarker(MarkerOptions().position(LatLng(0.0, 0.0)))) { "no marker" }.rotation = 1f
            }
        }
        private val SET_MARKER_FLAT: String by lazy {
            delegateMethodCalledBy("addMarker") {
                checkNotNull(it.addMarker(MarkerOptions().position(LatLng(0.0, 0.0)))) { "no marker" }.isFlat = true
            }
        }
        private val REMOVE_MARKER: String by lazy {
            delegateMethodCalledBy("addMarker") {
                checkNotNull(it.addMarker(MarkerOptions().position(LatLng(0.0, 0.0)))) { "no marker" }.remove()
            }
        }

        private fun delegateMethodCalledBy(adder: String, callSetter: (GoogleMap) -> Unit): String {
            var called: String? = null
            val probe = GoogleMap(
                fakeDelegate(IGoogleMapDelegate::class.java) { method, _ ->
                    if (method.name != adder) return@fakeDelegate null
                    fakeDelegate(method.returnType) { setter, _ ->
                        called = setter.name
                        null
                    }
                }
            )
            callSetter(probe)
            return checkNotNull(called) { "the setter called no delegate method" }
        }

        /**
         * Installs fake factories behind [CameraUpdateFactory] and [BitmapDescriptorFactory], which
         * `MapsInitializer` would otherwise fill from Google Play services. Needed by a test that
         * renders the map; the factories are static, so [uninstallFactories] undoes it.
         */
        fun installFactories() {
            CameraUpdateFactory.zza(
                fakeDelegate(ICameraUpdateFactoryDelegate::class.java) { method, args ->
                    current?.recordCameraUpdate(method.name, args.orEmpty())
                    null
                }
            )
            // Its setter takes an obfuscated interface type: find it by its signature.
            val setter = BitmapDescriptorFactory::class.java.methods.single {
                it.name == "zza" && it.parameterTypes.size == 1 && it.parameterTypes[0].isInterface
            }
            setter.invoke(
                null,
                fakeDelegate(setter.parameterTypes[0]) { _, args ->
                    (args?.firstOrNull() as? Bitmap)?.let { ObjectWrapper.wrap(it) }
                }
            )
        }

        /**
         * Puts both factories back to uninitialized, as on a device whose Maps SDK did not initialize:
         * [CameraUpdateFactory] then throws `NullPointerException` on use. The factories are static, so a
         * test that must not see an earlier test's fakes calls this first.
         */
        fun uninstallFactories() {
            // The setters reject null, so clear the private static field `zza` each factory keeps its delegate in.
            listOf(CameraUpdateFactory::class.java, BitmapDescriptorFactory::class.java).forEach { factory ->
                factory.getDeclaredField("zza")
                    .apply { isAccessible = true }
                    .set(null, null)
            }
        }
    }
}

/** A camera update that fits [bounds] into [width] by [height] pixels, [padding] pixels from each edge. */
data class CameraFit(val bounds: LatLngBounds, val width: Int, val height: Int, val padding: Int)

/** A line on a [FakeGoogleMap]; [color] is an ARGB value, [zIndex] and [width] (in pixels) those it was added with. */
class FakePolyline(color: Int, val zIndex: Float, width: Float) {
    var color: Int = color
        internal set
    var width: Float = width
        internal set

    /** How often the width was set after the line was added. */
    var widthChanges: Int = 0
        internal set
}

/** A marker on a [FakeGoogleMap]; [icon] is null when it is no bitmap (the SDK's default marker). */
class FakeMarker(val title: String?, icon: Bitmap?, position: LatLng?) {
    var icon: Bitmap? = icon
        internal set
    var position: LatLng? = position
        internal set

    /** Degrees clockwise. */
    var rotation: Float = 0f
        internal set

    /** Whether it lies on the map, and turns and tilts with it. */
    var isFlat: Boolean = false
        internal set

    /** The one it was added with. */
    var zIndex: Float = 0f
        internal set

    /** False once the marker was removed. */
    var isOnMap: Boolean = true
        internal set
    internal var delegate: Any? = null
}

/** What a `MapView` was told of its lifecycle. The SDK forbids any use of it after [isDestroyed]. */
class MapViewLife {
    var isStarted: Boolean = false
        internal set
    var isDestroyed: Boolean = false
        internal set

    /** More than one is a mistake of the caller. */
    var creations: Int = 0
        internal set
}

/**
 * Stands in for [MapView] under Robolectric: no Google Play services lifecycle, and [getMapAsync]
 * answers at once with [FakeGoogleMap.current]'s map. Enabled per test class with
 * `@Config(shadows = [ShadowMapView::class])`.
 */
@Implements(MapView::class)
class ShadowMapView : ShadowViewGroup() { // A shadow extends the shadow of its class's superclass chain.

    @RealObject
    private val realMapView: MapView? = null
    private val life = MapViewLife()

    @Implementation
    @Suppress("FunctionName", "TestFunctionName") // Robolectric's name for a constructor.
    fun __constructor__(context: Context, options: GoogleMapOptions?) {
        FakeGoogleMap.current?.createdWithCamera = options?.camera
        FakeGoogleMap.current?.views?.add(life)
        Shadow.invokeConstructor(
            MapView::class.java,
            realMapView,
            ClassParameter.from(Context::class.java, context),
            ClassParameter.from(GoogleMapOptions::class.java, options)
        )
    }

    @Implementation
    fun getMapAsync(callback: OnMapReadyCallback) {
        callback.onMapReady(checkNotNull(FakeGoogleMap.current) { "FakeGoogleMap.current is not set" }.map)
    }

    // Robolectric matches a shadow method to the real MapView.onCreate(Bundle), so the parameter stays
    // although the shadow ignores it.
    @Implementation
    fun onCreate(@Suppress("UNUSED_PARAMETER") savedInstanceState: Bundle?) {
        life.creations++
    }

    @Implementation
    fun onStart() {
        life.isStarted = true
    }

    @Implementation
    fun onResume() = Unit

    @Implementation
    fun onPause() = Unit

    @Implementation
    fun onStop() {
        life.isStarted = false
    }

    @Implementation
    fun onDestroy() {
        life.isDestroyed = true
    }

    @Implementation
    fun onLowMemory() = Unit
}

/** [override] answers first; a `null` from it means "use the default". */
private fun <T : Any> fakeDelegate(type: Class<T>, override: (Method, Array<out Any?>?) -> Any?): T {
    val proxy = Proxy.newProxyInstance(type.classLoader, arrayOf(type)) { proxy, method, args ->
        when (method.name) {
            "equals" -> proxy === args?.firstOrNull()
            "hashCode" -> System.identityHashCode(proxy)
            "toString" -> "Fake${type.simpleName}"
            else -> override(method, args) ?: defaultValue(method.returnType)
        }
    }
    return checkNotNull(type.cast(proxy)) { "the proxy implements ${type.name}" }
}

private fun defaultValue(type: Class<*>): Any? = when {
    type == Void.TYPE -> null
    type == java.lang.Boolean.TYPE -> false
    type == Integer.TYPE -> 0
    type == java.lang.Long.TYPE -> 0L
    type == java.lang.Float.TYPE -> 0f
    type == java.lang.Double.TYPE -> 0.0
    type == CameraPosition::class.java -> CameraPosition.fromLatLngZoom(LatLng(0.0, 0.0), 0f)
    type.isInterface && type.name.startsWith("com.google.android.gms.") -> fakeDelegate(type) { _, _ -> null }
    else -> null
}
