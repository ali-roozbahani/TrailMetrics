package dev.roozbahani.trailmetrics.benchmark

import androidx.benchmark.macro.CompilationMode
import androidx.benchmark.macro.ExperimentalMetricApi
import androidx.benchmark.macro.StartupMode
import androidx.benchmark.macro.TraceSectionMetric
import androidx.benchmark.macro.junit4.MacrobenchmarkRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Until
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/**
 * `first_map_frame_ms` of docs/performance/: the app's process is killed before each iteration, the launcher intent
 * starts it, and [TraceSectionMetric] reports the app's `first_map_frame` trace section (`FirstMapFrameTrace` in
 * core-ui), from `Application.onCreate` to the Route map's first `onMapLoaded`. Each iteration waits until the map
 * carries its loaded tag and fails when it never does: a build whose map never loads (no Maps key, no network) gives
 * no number rather than a wrong one. Location (and notifications) are granted before each iteration, as for a user who
 * granted them: otherwise the location disclosure opens over Route at every start, and UI Automator searches that
 * dialog's window only. [CompilationMode.None], as [ColdStartBenchmark].
 */
@OptIn(ExperimentalMetricApi::class)
@RunWith(AndroidJUnit4::class)
class FirstMapFrameBenchmark {

    @get:Rule
    val benchmarkRule = MacrobenchmarkRule()

    @Test
    fun coldStartToFirstMapFrame() = benchmarkRule.measureRepeated(
        packageName = TARGET_PACKAGE,
        metrics = listOf(TraceSectionMetric(SECTION_NAME, TraceSectionMetric.Mode.First)),
        iterations = ITERATIONS,
        startupMode = StartupMode.COLD,
        compilationMode = CompilationMode.None(),
        setupBlock = {
            PERMISSIONS.forEach { device.executeShellCommand("pm grant $TARGET_PACKAGE $it") }
            pressHome()
        },
    ) {
        startActivityAndWait()
        check(device.wait(Until.hasObject(By.res(MAP_LOADED_TAG)), MAP_WAIT_MS)) {
            "the Route map did not load within $MAP_WAIT_MS ms (foreground package ${device.currentPackageName})"
        }
    }

    private companion object {
        const val TARGET_PACKAGE = "dev.roozbahani.trailmetrics"
        const val ITERATIONS = 20

        // The names of FirstMapFrameTrace in core-ui, which this module cannot depend on (it drives the app from
        // outside).
        const val SECTION_NAME = "first_map_frame"
        const val MAP_LOADED_TAG = "route_map_loaded"
        const val MAP_WAIT_MS = 30_000L
        val PERMISSIONS = listOf(
            "android.permission.ACCESS_FINE_LOCATION",
            "android.permission.ACCESS_COARSE_LOCATION",
            "android.permission.POST_NOTIFICATIONS",
        )
    }
}
