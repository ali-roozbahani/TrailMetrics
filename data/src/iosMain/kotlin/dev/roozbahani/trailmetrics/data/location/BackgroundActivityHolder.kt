package dev.roozbahani.trailmetrics.data.location

/** A running `CLBackgroundActivitySession`, so a test can see when it ends. */
internal fun interface BackgroundActivity {
    fun invalidate()
}

/**
 * Holds one background activity from the start of a recording to its end, the pauses included. While it is held the app
 * counts as in use, so with when-in-use authorization the location updates can start again from the background (Resume
 * in the Live Activity). The system starts a new one only while the app is in the foreground, so it is not given up and
 * made again at a pause; in a process launched in the background, [begin] takes up the one that was running.
 */
internal class BackgroundActivityHolder(private val begin: () -> BackgroundActivity) {
    private var held: BackgroundActivity? = null

    fun setHeld(isHeld: Boolean) {
        if (isHeld) {
            if (held == null) held = begin()
        } else {
            held?.invalidate()
            held = null
        }
    }
}
