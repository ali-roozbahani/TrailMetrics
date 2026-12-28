package dev.roozbahani.trailmetrics.core.map

import android.annotation.SuppressLint
import android.content.Context
import android.os.Bundle
import android.view.ViewGroup
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import com.google.android.gms.maps.GoogleMapOptions
import com.google.android.gms.maps.MapView
import com.google.android.gms.maps.model.LatLng

/**
 * Keeps the map of a screen while the screen is away, so that it is there at once, with its tiles, when the screen
 * comes back. Without it `GoogleMap` destroys its map with the screen and loads a new one.
 *
 * While the screen is away the map is stopped: it draws nothing. Google asks for one map at a time, so [release] it
 * when another screen shows a map. Main thread only.
 */
class MapKeeper internal constructor() {
    private var kept: KeptMapView? = null
    private var history = MapCameraHistory()

    /** Call it once per visit of the screen: the history of the kept map, or a new one when a new map comes. */
    fun cameraHistory(): MapCameraHistory {
        if (kept?.isInUse != false) history = MapCameraHistory()
        return history
    }

    internal fun viewFor(context: Context, options: GoogleMapOptions): MapView {
        val known = kept
        return when {
            // The screen comes back while it still leaves: two compositions cannot share a view.
            known?.isInUse == true -> MapView(context, options)
            known != null && known.context === context -> known.apply { useAgain() }
            else -> {
                release()
                KeptMapView(context, options).also { kept = it }
            }
        }
    }

    /** Lets go of the map: now when its screen is away, else when the screen lets go of it. */
    fun release() {
        kept?.stopKeeping()
        kept = null
    }
}

/**
 * What a screen moved the camera of one map to, so that a screen which comes back to its map does not move it again
 * from where the user left it. Not saved with the screen: a new map after process death starts a new one.
 */
class MapCameraHistory {
    var startPoint: LatLng? = null
    var isPlanSeen = false
}

/** The keeper of the [TrailGoogleMap] below it. Null, as for most screens: the map goes with its screen. */
val LocalMapKeeper = staticCompositionLocalOf<MapKeeper?> { null }

/** A [MapKeeper] that is released with this composition: call it above the navigation, not in the screen it is for. */
@Composable
fun rememberMapKeeper(): MapKeeper {
    val keeper = remember { MapKeeper() }
    DisposableEffect(keeper) {
        onDispose { keeper.release() }
    }
    return keeper
}

/**
 * `GoogleMap` creates and destroys the view it is given with its own composition. This one is created once, and the
 * destruction waits for [stopKeeping].
 */
@SuppressLint("ViewConstructor") // Never inflated from XML.
private class KeptMapView(context: Context, options: GoogleMapOptions) : MapView(context, options) {
    // Null while the superclass's constructor runs.
    private val attachListeners: MutableList<OnAttachStateChangeListener>? = mutableListOf()
    private var isCreated = false
    private var isKept = true

    var isInUse = true
        private set

    /**
     * `GoogleMap` never removes the attach listener that it adds for each composition. The one of the last composition
     * would start this view with a lifecycle that has ended, which throws.
     */
    fun useAgain() {
        attachListeners?.toList()?.forEach(::removeOnAttachStateChangeListener)
        (parent as? ViewGroup)?.removeView(this)
        isInUse = true
    }

    fun stopKeeping() {
        isKept = false
        if (!isInUse) super.onDestroy()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        if (isCreated) return
        isCreated = true
        super.onCreate(savedInstanceState)
    }

    override fun onDestroy() {
        isInUse = false
        if (!isKept) super.onDestroy()
    }

    override fun addOnAttachStateChangeListener(listener: OnAttachStateChangeListener) {
        attachListeners?.add(listener)
        super.addOnAttachStateChangeListener(listener)
    }

    override fun removeOnAttachStateChangeListener(listener: OnAttachStateChangeListener) {
        attachListeners?.remove(listener)
        super.removeOnAttachStateChangeListener(listener)
    }
}
