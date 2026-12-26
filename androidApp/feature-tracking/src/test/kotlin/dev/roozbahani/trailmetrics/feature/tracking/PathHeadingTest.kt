package dev.roozbahani.trailmetrics.feature.tracking

import dev.roozbahani.trailmetrics.domain.model.Coordinates
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class PathHeadingTest {

    @Test
    fun `the heading is unknown before the first movement, follows the path and stays while standing`() {
        assertNull(PathHeading().after(emptyList()).degrees)
        val atStart = PathHeading().after(NORTHWARD.take(1))
        assertNull(atStart.degrees)

        val north = atStart.after(NORTHWARD)
        assertEquals(0.0, assertNotNull(north.degrees), 0.1)
        val east = north.after(NORTHWARD + EAST)
        assertEquals(90.0, assertNotNull(east.degrees), 0.1)
        assertEquals(east.degrees, east.after(NORTHWARD + EAST + STANDING).degrees)
    }

    @Test
    fun `a new point reads that point and the one before it, not the whole path`() {
        val path = ReadCountingList(NORTHWARD + EAST)
        val before = PathHeading().after(NORTHWARD)

        before.after(path)

        assertEquals(listOf(NORTHWARD.lastIndex, NORTHWARD.size), path.readIndexes.distinct().sorted())
    }

    @Test
    fun `another session's path starts again`() {
        val north = PathHeading().after(NORTHWARD)

        assertNull(north.after(listOf(EAST)).degrees)
        assertNull(north.after(List(NORTHWARD.size + 1) { FAR }).degrees)
        assertNull(north.after(emptyList()).degrees)
    }

    private class ReadCountingList(private val items: List<Coordinates>) : AbstractList<Coordinates>() {
        val readIndexes = mutableListOf<Int>()
        override val size = items.size
        override fun get(index: Int): Coordinates = items[index].also { readIndexes += index }
    }

    private companion object {
        val NORTHWARD = listOf(Coordinates(52.370, 4.89), Coordinates(52.371, 4.89), Coordinates(52.372, 4.89))
        val EAST = Coordinates(52.372, 4.90)
        val STANDING = Coordinates(52.372, 4.90001)
        val FAR = Coordinates(53.0, 5.0)
    }
}
