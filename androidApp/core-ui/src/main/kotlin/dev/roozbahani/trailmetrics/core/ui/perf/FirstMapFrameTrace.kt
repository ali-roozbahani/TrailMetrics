package dev.roozbahani.trailmetrics.core.ui.perf

import android.os.Build
import android.os.Trace
import java.util.concurrent.atomic.AtomicBoolean

/**
 * The trace section of `first_map_frame_ms` (docs/performance/android-first-map-frame.md): from the application's
 * `onCreate` to the first time the Route screen's map has loaded, once per process. Macrobenchmark reads it by
 * [SECTION_NAME]. An async section (API 29 and above; below, nothing is traced), because it begins and ends in
 * different calls. Outside a trace capture both calls cost a check of whether tracing is on.
 */
object FirstMapFrameTrace {
    const val SECTION_NAME = "first_map_frame"

    /** The tag the Route map carries for UI Automator once it has loaded (a resource id, see `MainActivity`). */
    const val MAP_LOADED_TAG = "route_map_loaded"

    private const val COOKIE = 0
    private val began = AtomicBoolean(false)
    private val ended = AtomicBoolean(false)

    /** Begins the section; only the first call of the process counts. */
    fun begin() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && began.compareAndSet(false, true)) {
            Trace.beginAsyncSection(SECTION_NAME, COOKIE)
        }
    }

    /** Ends the section at the first loaded Route map of the process; later loads do nothing. */
    fun end() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && began.get() && ended.compareAndSet(false, true)) {
            Trace.endAsyncSection(SECTION_NAME, COOKIE)
        }
    }
}
