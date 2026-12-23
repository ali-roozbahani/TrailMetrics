package dev.roozbahani.trailmetrics.feature.history

import androidx.compose.ui.geometry.Size
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import org.junit.Test
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.test.assertTrue

/** Where the History card's map image sits (`design/history/spec.md`, "History card"). */
class CardImageTest {

    @Test
    fun `an image of any shape fills the card with its centre at 38 percent`() {
        val images = listOf(Size(1080f, 2100f), Size(1080f, 1080f), Size(2100f, 1080f), Size(4000f, 500f))
        val cards = listOf(IntSize(1000, 540), IntSize(2200, 540), IntSize(1000, 1400))

        images.forEach { image ->
            cards.forEach { card ->
                val cardSize = Size(card.width.toFloat(), card.height.toFloat())
                val scale = CardImageScale.computeScaleFactor(image, cardSize).scaleX
                val drawn = IntSize((image.width * scale).roundToInt(), (image.height * scale).roundToInt())
                val offset = CardImageAlignment.align(drawn, card, LayoutDirection.Ltr)
                val where = "$image in $card: $drawn at $offset"

                assertTrue(offset.x <= 0 && offset.x + drawn.width >= card.width - 1, "no gap at the sides: $where")
                assertTrue(offset.y <= 0 && offset.y + drawn.height >= card.height - 1, "no gap above or below: $where")
                val center = (offset.y + drawn.height / 2f) / card.height
                assertTrue(abs(center - 0.38f) < 0.01f, "the centre is at $center: $where")
            }
        }
    }
}
