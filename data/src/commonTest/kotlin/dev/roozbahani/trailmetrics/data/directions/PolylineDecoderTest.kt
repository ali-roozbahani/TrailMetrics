package dev.roozbahani.trailmetrics.data.directions

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

class PolylineDecoderTest {

    @Test
    fun `reference polyline decodes to its three points in order`() {
        val points = decodePolyline(PolylineFixtures.REFERENCE)

        assertEquals(
            PolylineFixtures.REFERENCE_POINTS,
            points.map { it.coordinates.latitude to it.coordinates.longitude },
        )
        assertEquals(listOf(0, 1, 2), points.map { it.order })
    }

    @Test
    fun `empty polyline decodes to no points`() {
        assertEquals(emptyList(), decodePolyline(""))
    }

    @Test
    fun `polyline truncated mid-chunk throws IllegalArgumentException naming the index`() {
        val error = assertFailsWith<IllegalArgumentException> { decodePolyline(PolylineFixtures.TRUNCATED) }

        assertTrue(error.message.orEmpty().contains("index ${PolylineFixtures.TRUNCATED.length}"), error.message)
    }

    @Test
    fun `polyline ending on a continuation bit throws IllegalArgumentException naming the index`() {
        val error = assertFailsWith<IllegalArgumentException> { decodePolyline(PolylineFixtures.UNTERMINATED) }

        assertTrue(error.message.orEmpty().contains("index ${PolylineFixtures.UNTERMINATED.length}"), error.message)
    }

    @Test
    fun `polyline ending after a latitude chunk throws IllegalArgumentException naming the index`() {
        val latitudeOnly = PolylineFixtures.REFERENCE.take(5)

        val error = assertFailsWith<IllegalArgumentException> { decodePolyline(latitudeOnly) }

        assertTrue(error.message.orEmpty().contains("index 5"), error.message)
    }

    @Test
    fun `character below the encoded range throws IllegalArgumentException naming the index`() {
        val error = assertFailsWith<IllegalArgumentException> { decodePolyline(PolylineFixtures.BELOW_RANGE) }

        assertEquals("Malformed polyline: invalid character code 32 at index 4", error.message)
    }

    @Test
    fun `character above the encoded range throws IllegalArgumentException naming the index`() {
        // DEL (code 127) is one above '~', the highest valid character.
        val error = assertFailsWith<IllegalArgumentException> { decodePolyline("\u007F??") }

        assertEquals("Malformed polyline: invalid character code 127 at index 0", error.message)
    }

    @Test
    fun `non-ASCII character throws IllegalArgumentException naming the index`() {
        val error = assertFailsWith<IllegalArgumentException> { decodePolyline("??\u00E9??") }

        assertEquals("Malformed polyline: invalid character code 233 at index 2", error.message)
    }

    @Test
    fun `boundary characters question mark and tilde still decode`() {
        // '?' is 0 with no continuation; '~@' is a two-chunk value: 0x3f | (1 shl 5) = 63, zig-zag decoded to -32.
        val points = decodePolyline("?~@")

        assertEquals(listOf(0.0 to -32 / 1E5), points.map { it.coordinates.latitude to it.coordinates.longitude })
    }
}
