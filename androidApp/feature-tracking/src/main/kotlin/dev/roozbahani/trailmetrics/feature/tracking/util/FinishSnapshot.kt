package dev.roozbahani.trailmetrics.feature.tracking.util

import android.graphics.Bitmap
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.LatLngBounds
import dev.roozbahani.trailmetrics.core.map.toMapWorldPoint
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

/**
 * The picture of a finished activity, with the whole [path] inside [box] around its centre ([finishSnapshotBox]); null
 * when the map gives none. [padding] is the map's own, which moves what the camera shows off the picture's centre and
 * is made up for here.
 * Without a network the map's tiles may never come: after [drawLimit] the picture is taken of what the map shows then.
 * The camera stays where the picture was taken. Call it on the main thread.
 */
internal suspend fun GoogleMap.finishSnapshot(
    path: List<Coordinates>,
    box: IntSize,
    padding: MapPadding,
    density: Density,
    drawLimit: Duration = MAP_DRAW_LIMIT
): Bitmap? {
    if (path.isNotEmpty() && box.width > 0 && box.height > 0) {
        showWholePath(path, box, padding, density)
        withTimeoutOrNull(drawLimit) { awaitLoaded() }
    }
    return suspendCancellableCoroutine { continuation ->
        snapshot { bitmap -> continuation.resume(bitmap) }
    }
}

private fun GoogleMap.showWholePath(path: List<Coordinates>, box: IntSize, padding: MapPadding, density: Density) {
    val bounds = LatLngBounds.builder().apply {
        path.forEach { include(LatLng(it.latitude, it.longitude)) }
    }.build()
    // Flat and north up whatever view was shown: a fit into a turned map would leave out a part of the path.
    if (cameraPosition.tilt != 0f || cameraPosition.bearing != 0f) {
        val flat = CameraPosition.builder(cameraPosition).tilt(0f).bearing(0f).build()
        moveCamera(CameraUpdateFactory.newCameraPosition(flat))
    }
    // The SDK takes the map's padding off the size a fit is given.
    val width = box.width + padding.left + padding.right
    val height = box.height + padding.top + padding.bottom
    moveCamera(CameraUpdateFactory.newLatLngBounds(bounds, width, height, 0))
    if (cameraPosition.zoom > MAX_ZOOM) moveCamera(CameraUpdateFactory.zoomTo(MAX_ZOOM))
    // The path is now at the centre of the part the padding leaves free; the picture shows the whole map. Not with
    // `scrollBy`: in `moveCamera` it left the map where it was (measured with Google Play services' Maps on API 37).
    val toPictureCentre = Offset((padding.left - padding.right) / 2f, (padding.top - padding.bottom) / 2f)
    val fitted = cameraPosition
    val target = fitted.target.toMapWorldPoint().movedBy(toPictureCentre, fitted.zoom, density).toLatLng()
    moveCamera(CameraUpdateFactory.newCameraPosition(CameraPosition.builder(fitted).target(target).build()))
}

/** The map's padding in pixels. */
internal data class MapPadding(val left: Int, val top: Int, val right: Int, val bottom: Int) {
    companion object {
        fun of(padding: PaddingValues, density: Density, direction: LayoutDirection) = with(density) {
            MapPadding(
                left = padding.calculateLeftPadding(direction).roundToPx(),
                top = padding.calculateTopPadding().roundToPx(),
                right = padding.calculateRightPadding(direction).roundToPx(),
                bottom = padding.calculateBottomPadding().roundToPx()
            )
        }
    }
}

private suspend fun GoogleMap.awaitLoaded() {
    try {
        suspendCancellableCoroutine { continuation ->
            setOnMapLoadedCallback { if (continuation.isActive) continuation.resume(Unit) }
        }
    } finally {
        // Not in invokeOnCancellation: that runs on the thread that cancels, which is not the main one after a timeout
        // on Compose's dispatcher, and the SDK throws there.
        setOnMapLoadedCallback(null)
    }
}

/**
 * The part of the map's picture, around its centre, that stays free on the History card (`ActivityCard`,
 * `design/history/spec.md`): the card crops the picture, and the chips at its top and the values at its bottom cover
 * it.
 */
internal fun finishSnapshotBox(mapSize: IntSize, density: Density): IntSize = with(density) {
    if (mapSize.width == 0 || mapSize.height == 0) return IntSize.Zero
    // As `CardImageScale`: the picture fills the card's width, or the height the card gives it when that needs more.
    val cardScale = max(
        (mapSize.width - CARD_SIDE_MARGINS.toPx()) / mapSize.width,
        CARD_IMAGE_HEIGHT.toPx() / mapSize.height
    )
    // The shorter side: a picture taken in landscape is cut at its sides on a card in portrait.
    val width = min(mapSize.width, mapSize.height) - PATH_SIDE_MARGINS.toPx()
    return IntSize(
        width = width.roundToInt().coerceAtLeast(1),
        height = (CARD_FREE_HEIGHT.toPx() / cardScale).roundToInt().coerceAtLeast(1)
    )
}

private val CARD_SIDE_MARGINS = 32.dp

/** The image's height on a card of 200 dp whose image has its centre at 38 % of the height and reaches the bottom. */
private val CARD_IMAGE_HEIGHT = 248.dp

/** Around the image's centre, 76 dp under the card's top: the chips end at about 40 dp, the values begin at 122. */
private val CARD_FREE_HEIGHT = 64.dp

/** Room for the location's arrow and the card's round corners. */
private val PATH_SIDE_MARGINS = 48.dp

/** A short path is not shown closer than the live map shows it. */
private const val MAX_ZOOM = 15f

internal val MAP_DRAW_LIMIT = 3.seconds
