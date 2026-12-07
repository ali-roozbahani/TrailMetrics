package dev.roozbahani.trailmetrics.domain.model

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertSame

class RecordedPathTest {

    private fun point(index: Int) = Coordinates(latitude = index / 1000.0, longitude = -index / 1000.0)

    @Test
    fun `every point added is read back in order, across a tail, a first tree level and a deeper one`() {
        // 32 fill the tail, 1056 fill the first tree level, 32800 the second: this count reaches a third.
        val count = 40_000
        var path = RecordedPath.of(emptyList())
        repeat(count) { path = path.plus(point(it)) }

        assertEquals(count, path.size)
        assertEquals(List(count) { point(it) }, path)
    }

    @Test
    fun `a list that exists keeps its points when another is made from it`() {
        var path = RecordedPath.of(emptyList())
        repeat(1_100) { path = path.plus(point(it)) }
        val before = path

        val longer = before.plus(point(5_000))
        // A second list made from the same one: neither sees the other's point.
        val other = before.plus(point(6_000))

        assertEquals(List(1_100) { point(it) }, before)
        assertEquals(point(5_000), longer.last())
        assertEquals(point(6_000), other.last())
        assertEquals(1_101, longer.size)
    }

    @Test
    fun `a recorded path is taken as it is, any other list is copied`() {
        val path = RecordedPath.of(listOf(point(0), point(1)))

        assertSame(path, RecordedPath.of(path))
        assertEquals(listOf(point(0), point(1)), path)
    }

    @Test
    fun `an index outside the list throws`() {
        val path = RecordedPath.of(listOf(point(0)))

        assertFailsWith<IndexOutOfBoundsException> { path[1] }
        assertFailsWith<IndexOutOfBoundsException> { path[-1] }
    }
}
