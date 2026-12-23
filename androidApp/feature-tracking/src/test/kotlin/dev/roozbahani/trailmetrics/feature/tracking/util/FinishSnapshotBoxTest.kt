package dev.roozbahani.trailmetrics.feature.tracking.util

import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import org.junit.Test
import kotlin.math.max
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Where the recorded path goes in the picture saved at Finish, checked against the History card's crop
 * (`design/history/spec.md`, "History card"): a card of 200 dp with the picture's centre at 76 dp.
 */
class FinishSnapshotBoxTest {
    private val density = Density(DENSITY)

    @Test
    fun `the box is clear of the chips and the values on narrow and wide phones`() {
        listOf(320 to 568, 360 to 640, 411 to 820, 480 to 1000).forEach { (width, height) ->
            assertClearOnCard(mapWidth = width, mapHeight = height, cardWidth = width - 32f)
        }
    }

    @Test
    fun `a picture taken in landscape is clear on a card in portrait`() {
        assertClearOnCard(mapWidth = 891, mapHeight = 340, cardWidth = 379f)
    }

    @Test
    fun `a map without a size has no box`() {
        assertEquals(IntSize.Zero, finishSnapshotBox(IntSize.Zero, density))
    }

    private fun assertClearOnCard(mapWidth: Int, mapHeight: Int, cardWidth: Float) {
        val mapSize = IntSize((mapWidth * DENSITY).toInt(), (mapHeight * DENSITY).toInt())
        val box = finishSnapshotBox(mapSize, density)
        val scale = max(cardWidth / mapWidth, 248f / mapHeight)
        val halfHeight = box.height / DENSITY * scale / 2
        val width = box.width / DENSITY * scale

        assertTrue(76 - halfHeight >= 40, "$mapWidth x $mapHeight: under the chips, half height $halfHeight")
        assertTrue(76 + halfHeight <= 122, "$mapWidth x $mapHeight: above the values, half height $halfHeight")
        assertTrue(width < cardWidth, "$mapWidth x $mapHeight: $width wide on a card of $cardWidth")
    }

    private companion object {
        const val DENSITY = 2.625f
    }
}
