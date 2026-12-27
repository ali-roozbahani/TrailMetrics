package dev.roozbahani.trailmetrics.feature.tracking

import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.captionBar
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.systemBars
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.getDisplayCutoutBounds
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import kotlin.math.roundToInt

/**
 * The margins of `design/tracking/spec.md`, "Layout" (Landscape), in pixels. They are measured from the window's edges
 * and not from the side safe areas: beside a camera cutout only what is level with it moves in, to its inner edge
 * ([leftAt], [rightAt]). A system bar that is wider than a margin takes the margin's place, as in portrait: what is
 * under it cannot be tapped. The status bar does so only where the system keeps it ([HideStatusBarInLandscape]).
 */
internal data class LandscapeEdges(
    val left: Int,
    val top: Int,
    val right: Int,
    val bottom: Int,
    /** What a centred element leaves free at both sides, so it is clear of a cutout at any height. */
    val besideCentre: Int,
    val maxCentredWidth: Int,
    val maxControlsWidth: Int,
    val cutouts: List<IntRect>
) {
    fun leftAt(windowWidth: Int, top: Int, bottom: Int): Int =
        cutoutsLevelWith(top, bottom).filter { it.center.x * 2 < windowWidth }.maxOfOrNull { it.right }
            .let { maxOf(left, it ?: 0) }

    fun rightAt(windowWidth: Int, top: Int, bottom: Int): Int =
        cutoutsLevelWith(top, bottom).filter { it.center.x * 2 >= windowWidth }.maxOfOrNull { windowWidth - it.left }
            .let { maxOf(right, it ?: 0) }

    private fun cutoutsLevelWith(top: Int, bottom: Int) = cutouts.filter { it.top < bottom && it.bottom > top }

    fun centredWidth(windowWidth: Int): Int = minOf(maxCentredWidth, windowWidth - besideCentre * 2).coerceAtLeast(0)

    /** Where a finish card or controls of [size] are in [window]; empty for an empty [size]. */
    fun bottomArea(size: IntSize, isFinishCard: Boolean, window: IntSize): IntRect {
        val areaBottom = window.height - bottom
        val areaTop = areaBottom - size.height
        val areaLeft = if (isFinishCard) {
            (window.width - size.width) / 2
        } else {
            window.width - rightAt(window.width, areaTop, areaBottom) - size.width
        }
        return IntRect(areaLeft, areaTop, areaLeft + size.width, areaBottom)
    }
}

@Composable
internal fun landscapeEdges(cutouts: List<IntRect>): LandscapeEdges {
    val direction = LocalLayoutDirection.current
    val density = LocalDensity.current
    val bars = WindowInsets.systemBars
    val cutout = WindowInsets.displayCutout
    val captionBar = WindowInsets.captionBar
    val statusBar = WindowInsets.statusBars
    // In split screen an app cannot hide the bar. Elsewhere a visible one is there for a moment, after a swipe or
    // before it is hidden, and moves nothing.
    val isStatusBarKept = LocalActivity.current?.isInMultiWindowMode == true
    return with(density) {
        val side = TrailSpacing.space4.roundToPx()
        val left = maxOf(side, bars.getLeft(density, direction))
        val right = maxOf(side, bars.getRight(density, direction))
        LandscapeEdges(
            left = left,
            top = maxOf(
                TrailSpacing.space3.roundToPx(),
                cutout.getTop(density),
                captionBar.getTop(density),
                if (isStatusBarKept) statusBar.getTop(density) else 0
            ),
            right = right,
            bottom = maxOf(side, bars.getBottom(density), cutout.getBottom(density)),
            besideCentre = maxOf(left, right, cutout.getLeft(density, direction), cutout.getRight(density, direction)),
            maxCentredWidth = MAX_CENTRED_WIDTH.roundToPx(),
            maxControlsWidth = MAX_CONTROLS_WIDTH.roundToPx(),
            cutouts = cutouts
        )
    }
}

/**
 * Tells the bounds of the camera cutouts, in this element's pixels. `WindowInsets.displayCutout` has only the safe area
 * beside them, over the window's whole height.
 */
internal fun Modifier.onCutoutsChanged(onChanged: (List<IntRect>) -> Unit): Modifier =
    layout { measurable, constraints ->
        val placeable = measurable.measure(constraints)
        layout(placeable.width, placeable.height) {
            onChanged(
                getDisplayCutoutBounds().map { cutout ->
                    IntRect(
                        left = cutout.left.current(0f).roundToInt(),
                        top = cutout.top.current(0f).roundToInt(),
                        right = cutout.right.current(0f).roundToInt(),
                        bottom = cutout.bottom.current(0f).roundToInt()
                    )
                }
            )
            placeable.place(0, 0)
        }
    }

/** The metrics card, the finish card and the sheets. */
internal val MAX_CENTRED_WIDTH: Dp = 420.dp
private val MAX_CONTROLS_WIDTH = 320.dp
