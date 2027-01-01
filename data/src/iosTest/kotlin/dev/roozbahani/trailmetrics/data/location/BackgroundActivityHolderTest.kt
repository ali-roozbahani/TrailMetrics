package dev.roozbahani.trailmetrics.data.location

import kotlin.test.Test
import kotlin.test.assertEquals

class BackgroundActivityHolderTest {
    private var beginCount = 0
    private var invalidateCount = 0
    private val holder = BackgroundActivityHolder {
        beginCount++
        BackgroundActivity { invalidateCount++ }
    }

    @Test
    fun `a resume keeps the activity the session began with`() {
        holder.setHeld(true)
        holder.setHeld(true)

        assertEquals(1, beginCount)
        assertEquals(0, invalidateCount)
    }

    @Test
    fun `the end of the session invalidates it once`() {
        holder.setHeld(true)

        holder.setHeld(false)
        holder.setHeld(false)

        assertEquals(1, invalidateCount)
    }

    @Test
    fun `the next session begins a new one`() {
        holder.setHeld(true)
        holder.setHeld(false)

        holder.setHeld(true)

        assertEquals(2, beginCount)
        assertEquals(1, invalidateCount)
    }
}
