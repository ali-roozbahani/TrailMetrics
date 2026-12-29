package dev.roozbahani.trailmetrics.feature.tracking

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.Measurable
import androidx.compose.ui.layout.MeasureResult
import androidx.compose.ui.layout.MeasureScope
import androidx.compose.ui.layout.MultiContentMeasurePolicy
import androidx.compose.ui.layout.Placeable
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing

/** What lies over the map; one that shows nothing has no content. */
internal class LandscapeOverlays(
    val card: @Composable () -> Unit,
    val back: @Composable () -> Unit,
    val mapView: @Composable () -> Unit,
    val chip: @Composable () -> Unit,
    val messages: @Composable () -> Unit,
    val camera: LandscapeCameraButtons
)

/** The buttons that move the map. */
internal class LandscapeCameraButtons(val zoom: @Composable () -> Unit, val recenter: @Composable () -> Unit)

/** The finish card or the controls, of [size] without the empty space beside it. */
internal class LandscapeBottomArea(
    val size: IntSize,
    val isFinishCard: Boolean,
    /** Over the whole width; what it shows places itself with [landscapeBottomArea]. */
    val content: @Composable () -> Unit
)

/** How far, in pixels, the overlays reach into the map from its edges; [logoBottom] is the Google logo's line. */
internal data class LandscapeCover(val left: Int, val top: Int, val right: Int, val bottom: Int, val logoBottom: Int)

/**
 * `design/tracking/spec.md`, "Layout" (Landscape), and where nothing in it says where: a message is centred under the
 * card and the chip; without a card (`#tracking.not-started`) it is under Back.
 *
 * Large text on a low screen leaves too little height for that. Then the card scrolls above the controls, Re-center
 * and the zoom buttons go beside them, the chip moves out of their way, and a message covers the card rather than the
 * logo or a button.
 */
@Composable
internal fun TrackingLandscapeLayout(
    overlays: LandscapeOverlays,
    edges: LandscapeEdges,
    bottomArea: LandscapeBottomArea,
    onCoverChanged: (LandscapeCover) -> Unit,
    modifier: Modifier = Modifier
) {
    Layout(
        contents = LandscapeSlot.entries.map { slot ->
            when (slot) {
                LandscapeSlot.Card -> overlays.card
                LandscapeSlot.Back -> overlays.back
                LandscapeSlot.MapView -> overlays.mapView
                LandscapeSlot.Chip -> overlays.chip
                LandscapeSlot.Messages -> overlays.messages
                LandscapeSlot.Zoom -> overlays.camera.zoom
                LandscapeSlot.Recenter -> overlays.camera.recenter
                LandscapeSlot.BottomArea -> bottomArea.content
            }
        },
        modifier = modifier,
        measurePolicy = LandscapeMeasurePolicy(edges, bottomArea, onCoverChanged)
    )
}

private enum class LandscapeSlot { Card, Back, MapView, Chip, Messages, Zoom, Recenter, BottomArea }

private operator fun List<List<Measurable>>.get(slot: LandscapeSlot): Measurable? = this[slot.ordinal].firstOrNull()

private class LandscapeMeasurePolicy(
    private val edges: LandscapeEdges,
    private val bottomArea: LandscapeBottomArea,
    private val onCoverChanged: (LandscapeCover) -> Unit
) : MultiContentMeasurePolicy {

    override fun MeasureScope.measure(
        measurables: List<List<Measurable>>,
        constraints: Constraints
    ): MeasureResult {
        val window = IntSize(constraints.maxWidth, constraints.maxHeight)
        val spots = LandscapeSpots(
            window = window,
            edges = edges,
            bottom = edges.bottomArea(bottomArea.size, bottomArea.isFinishCard, window),
            gap = TrailSpacing.space2.roundToPx(),
            button = TrailSpacing.touchAndroid.roundToPx(),
            logoSize = IntSize(LOGO_WIDTH.roundToPx(), LOGO_HEIGHT.roundToPx())
        )
        val placed = placeAtEdges(measurables, spots, constraints) + placeAroundCard(measurables, spots)
        return layout(window.width, window.height) {
            placed.forEach { (content, at) -> content.place(at) }
        }
    }

    private fun placeAtEdges(
        measurables: List<List<Measurable>>,
        spots: LandscapeSpots,
        constraints: Constraints
    ): List<Pair<Placeable, IntOffset>> {
        val roundButton = Constraints.fixed(spots.button, spots.button)
        val bottomContent = measurables[LandscapeSlot.BottomArea]
            ?.measure(constraints.copy(minWidth = spots.window.width, minHeight = 0))
        return listOfNotNull(
            bottomContent?.let { it to IntOffset(0, spots.window.height - edges.bottom - it.height) },
            measurables[LandscapeSlot.Back]?.let { it.measure(roundButton) to spots.back.topLeft },
            measurables[LandscapeSlot.MapView]?.let { it.measure(roundButton) to spots.mapView.topLeft }
        )
    }

    /** The buttons over the map first, as the card ends above them, and then from the card down. */
    private fun placeAroundCard(
        measurables: List<List<Measurable>>,
        spots: LandscapeSpots
    ): List<Pair<Placeable, IntOffset>> {
        val card = measurables[LandscapeSlot.Card]
        val cardHeight = card?.minIntrinsicHeight(spots.cardWidth) ?: 0
        val anySize = Constraints(maxWidth = spots.window.width)
        val zoom = measurables[LandscapeSlot.Zoom]?.measure(anySize)
        val recenter = measurables[LandscapeSlot.Recenter]?.measure(anySize)
        val zoomSpot = zoom?.let { spots.zoom(IntSize(it.width, it.height), cardHeight) }
        val recenterSpot = recenter?.let { spots.recenter(IntSize(it.width, it.height), cardHeight, zoomSpot) }
        val buttonSpots = listOfNotNull(zoomSpot, recenterSpot)
        val cardContent = card?.measure(
            Constraints(
                minWidth = spots.cardWidth,
                maxWidth = spots.cardWidth,
                maxHeight = spots.maxCardHeight(buttonSpots)
            )
        )
        val topRowBottom = edges.top + maxOf(cardContent?.height ?: 0, spots.button)
        onCoverChanged(spots.cover(topRowBottom))

        val chip = measurables[LandscapeSlot.Chip]?.let { placeChip(it, spots, topRowBottom, buttonSpots) }
        val messagesTop = (chip?.let { (content, at) -> at.y + content.height } ?: topRowBottom) + spots.gap
        return listOfNotNull(
            zoom?.let { content -> zoomSpot?.let { content to it.topLeft } },
            recenter?.let { content -> recenterSpot?.let { content to it.topLeft } },
            cardContent?.let { it to IntOffset(spots.cardLeft, edges.top) },
            chip,
            measurables[LandscapeSlot.Messages]
                ?.let { placeMessages(it, spots, messagesTop, buttonSpots, isUnderCard = card != null) }
        )
    }

    private fun placeChip(
        chip: Measurable,
        spots: LandscapeSpots,
        topRowBottom: Int,
        buttons: List<IntRect>
    ): Pair<Placeable, IntOffset> {
        val top = topRowBottom + spots.gap
        val height = chip.minIntrinsicHeight(spots.cardWidth)
        val left = edges.leftAt(spots.window.width, top, top + height)
        val right = (buttons + spots.bottom)
            .filter { !it.isEmpty && it.top < top + height + spots.gap && it.bottom > top }
            .minOfOrNull { it.left - spots.gap }
            ?: (spots.window.width - edges.rightAt(spots.window.width, top, top + height))
        val content = chip.measure(Constraints(maxWidth = minOf(spots.cardWidth, right - left).coerceAtLeast(0)))
        val centred = (spots.window.width - content.width) / 2
        return content to IntOffset(minOf(centred, right - content.width).coerceAtLeast(left), top)
    }

    private fun placeMessages(
        messages: Measurable,
        spots: LandscapeSpots,
        wantedTop: Int,
        buttons: List<IntRect>,
        isUnderCard: Boolean
    ): Pair<Placeable, IntOffset> {
        val width = if (isUnderCard) spots.cardWidth else edges.centredWidth(spots.window.width)
        val left = if (isUnderCard) spots.cardLeft else edges.left
        val highest = if (isUnderCard) edges.top else wantedTop
        val lowest = (buttons + spots.bottom + spots.logo)
            .filter { !it.isEmpty && it.left < left + width && it.right > left }
            .minOfOrNull { it.top - spots.gap }
            ?: (spots.window.height - edges.bottom)
        val content = messages.measure(
            Constraints(minWidth = width, maxWidth = width, maxHeight = (lowest - highest).coerceAtLeast(0))
        )
        val top = minOf(wantedTop, lowest - content.height).coerceAtLeast(highest)
        val clearLeft = edges.leftAt(spots.window.width, top, top + content.height)
        return content to IntOffset(maxOf(left, clearLeft), top)
    }
}

/** The places in the window that do not depend on what the overlays measure. */
private class LandscapeSpots(
    val window: IntSize,
    private val edges: LandscapeEdges,
    val bottom: IntRect,
    val gap: Int,
    val button: Int,
    logoSize: IntSize
) {
    val back = IntRect(IntOffset(edges.leftAt(window.width, edges.top, edges.top + button), edges.top), square(button))
    val mapView = IntRect(
        IntOffset(window.width - edges.rightAt(window.width, edges.top, edges.top + button) - button, edges.top),
        square(button)
    )

    /** Back and the 2D/3D button are level with the card, so it leaves their width free at both sides. */
    val cardWidth = minOf(edges.maxCentredWidth, window.width - (edges.besideCentre + button + gap) * 2)
        .coerceAtLeast(0)
    val cardLeft = (window.width - cardWidth) / 2

    /** At the left on the bottom margin, or above the finish card or the controls where the window is that narrow. */
    val logo: IntRect = logoAbove(window.height - edges.bottom, logoSize).let { atMargin ->
        if (!bottom.isEmpty && bottom.left < atMargin.right + gap) logoAbove(bottom.top - gap, logoSize) else atMargin
    }

    private fun logoAbove(line: Int, size: IntSize) =
        IntRect(IntOffset(edges.leftAt(window.width, line - size.height, line), line - size.height), size)

    private fun isUnderCard(spot: IntRect) = spot.left < cardLeft + cardWidth && spot.right > cardLeft

    /** Above the finish card or the controls, level with their right edge; beside them as [beside] says. */
    fun zoom(size: IntSize, cardHeight: Int): IntRect {
        val above = aboveBottomArea(size, right = bottomRight)
        return if (isClear(above, cardHeight)) above else beside(size, neighbour = bottom) ?: above
    }

    /** Left of the zoom buttons, whose spot is [zoom]. */
    fun recenter(size: IntSize, cardHeight: Int, zoom: IntRect?): IntRect {
        val isZoomBeside = zoom != null && !bottom.isEmpty && zoom.bottom > bottom.top
        val right = if (zoom == null || isZoomBeside) bottomRight else zoom.left - gap
        val above = aboveBottomArea(size, right)
        val neighbour = zoom?.takeIf { isZoomBeside && it.right <= bottom.left } ?: bottom
        return if (isClear(above, cardHeight)) above else beside(size, neighbour) ?: above
    }

    private val bottomRight = if (bottom.isEmpty) window.width else bottom.right

    private fun aboveBottomArea(size: IntSize, right: Int): IntRect {
        val lowest = if (bottom.isEmpty) window.height - edges.bottom else bottom.top - gap
        val top = lowest - size.height
        val farthest = window.width - edges.rightAt(window.width, top, lowest)
        return IntRect(IntOffset(minOf(right, farthest) - size.width, top), size)
    }

    /** Whether the 2D/3D button and a card of [cardHeight] end above [spot]. */
    private fun isClear(spot: IntRect, cardHeight: Int) = spot.top >= edges.top + button + gap &&
        (!isUnderCard(spot) || spot.top >= edges.top + cardHeight + gap)

    /**
     * On the bottom margin, left of [neighbour] where the logo stays free, or else right of the finish card or the
     * controls; null where neither has the room.
     */
    private fun beside(size: IntSize, neighbour: IntRect): IntRect? {
        if (bottom.isEmpty) return null
        val top = bottom.bottom - size.height
        val left = neighbour.left - gap - size.width
        val right = bottom.right + gap
        val farthest = window.width - edges.rightAt(window.width, top, bottom.bottom)
        return when {
            left >= logo.right + gap -> left
            right + size.width <= farthest -> right
            else -> null
        }?.let { IntRect(IntOffset(it, top), size) }
    }

    fun maxCardHeight(buttons: List<IntRect>): Int {
        val lowest = (buttons + bottom)
            .filter { !it.isEmpty && isUnderCard(it) }
            .minOfOrNull { it.top - gap }
            ?: (window.height - edges.bottom)
        return (lowest - edges.top).coerceAtLeast(0)
    }

    /**
     * The controls at the right cover the bottom of the map only where they reach its middle, the column of the
     * location.
     */
    fun cover(topRowBottom: Int): LandscapeCover {
        val middle = (logo.left + window.width - edges.right) / 2
        val isMiddleCovered = !bottom.isEmpty && bottom.left < middle + button && bottom.right > middle - button
        return LandscapeCover(
            left = logo.left,
            top = topRowBottom,
            right = edges.right,
            bottom = if (isMiddleCovered) window.height - bottom.top + gap else edges.bottom,
            logoBottom = window.height - logo.bottom
        )
    }

    private fun square(side: Int) = IntSize(side, side)
}

/** Why a recording did not start, and the snackbars; they scroll where they get too little height. */
@Composable
internal fun LandscapeMessages(notStartedReason: NotStartedReason?, snackBarHostState: SnackbarHostState) {
    Column(modifier = Modifier.verticalScroll(rememberScrollState())) {
        notStartedReason?.let { NotStartedMessage(it) }
        SnackbarHost(hostState = snackBarHostState)
    }
}

internal fun LandscapeCover.toMapLayout(mapSize: DpSize, density: Density) = with(density) {
    TrackingMapLayout(
        padding = PaddingValues.Absolute(left.toDp(), top.toDp(), right.toDp(), bottom.toDp()),
        size = mapSize,
        logoBottom = logoBottom.toDp()
    )
}

/** The sheet is centred as the cards are. [window] is empty until the screen is laid out. */
internal fun landscapeSheetWidth(edges: LandscapeEdges, window: IntSize, density: Density): Dp =
    if (window.width == 0) MAX_CENTRED_WIDTH else with(density) { edges.centredWidth(window.width).toDp() }

/** Places the finish card or the controls in the full width of the window. */
internal fun Modifier.landscapeBottomArea(edges: LandscapeEdges, isFinishCard: Boolean): Modifier =
    layout { measurable, constraints ->
        val window = IntSize(constraints.maxWidth, constraints.maxHeight)
        val centredWidth = edges.centredWidth(window.width)
        val maxWidth = if (isFinishCard) centredWidth else minOf(edges.maxControlsWidth, centredWidth)
        val content = measurable.measure(constraints.copy(minWidth = 0, maxWidth = maxWidth, minHeight = 0))
        layout(window.width, content.height) {
            content.place(edges.bottomArea(IntSize(content.width, content.height), isFinishCard, window).left, 0)
        }
    }

/** A little more than the Maps SDK's logo is. */
private val LOGO_WIDTH = 80.dp
private val LOGO_HEIGHT = 32.dp
