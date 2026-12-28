package dev.roozbahani.trailmetrics.core.map

import android.graphics.Bitmap
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.CanvasDrawScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.core.graphics.createBitmap
import com.google.android.gms.maps.model.BitmapDescriptor
import com.google.android.gms.maps.model.BitmapDescriptorFactory

/**
 * A marker's icon of [size], drawn by [draw] once and again only when the size, the density, the layout direction or
 * one of [keys] changes: every other value that [draw] reads is a key. Used in a map's content only: the Maps SDK
 * makes no icon before a map exists.
 *
 * It is not maps-compose's `MarkerComposable`, which draws through a view that it adds to the map's window: on a screen
 * that is being left, that view has no size and the app ends with an `IllegalStateException` (maps-compose 8.3.0).
 */
@Composable
fun rememberMarkerIcon(size: DpSize, vararg keys: Any, draw: DrawScope.() -> Unit): BitmapDescriptor {
    val density = LocalDensity.current
    val direction = LocalLayoutDirection.current
    return remember(size, density, direction, *keys) {
        BitmapDescriptorFactory.fromBitmap(drawMarker(size, density, direction, draw))
    }
}

internal fun drawMarker(
    size: DpSize,
    density: Density,
    direction: LayoutDirection,
    draw: DrawScope.() -> Unit
): Bitmap {
    val bitmap = with(density) { createBitmap(size.width.roundToPx(), size.height.roundToPx()) }
    CanvasDrawScope().draw(
        density = density,
        layoutDirection = direction,
        canvas = Canvas(bitmap.asImageBitmap()),
        size = Size(bitmap.width.toFloat(), bitmap.height.toFloat()),
        block = draw
    )
    return bitmap
}
