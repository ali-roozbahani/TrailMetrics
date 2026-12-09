package dev.roozbahani.trailmetrics.seam

import android.app.Application
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.shared.di.initKoin
import dev.roozbahani.trailmetrics.trailMetricsAppModules
import dev.roozbahani.trailmetrics.warmUpFirstScreens
import kotlinx.coroutines.runBlocking
import org.junit.rules.ExternalResource
import org.koin.android.ext.koin.androidContext
import org.koin.core.context.GlobalContext
import org.koin.core.context.stopKoin

/**
 * The Android UI-test launch seam: for one test, the app's real Koin graph with fakes only at its edges
 * ([FakeEdges]: location, directions, storage). Opt-in per test; its one production part is the module list it shares
 * with the application, `trailMetricsAppModules`.
 *
 * `TrailMetricsApplication.onCreate` has already started the real graph and warmed it up when a test runs, so a
 * singleton built there would keep a real edge: overriding after the start is not safe. [before] therefore ends any
 * live session through the real graph's `TrackingSessionManager`, stops Koin and starts the graph again with the same
 * `initKoin` and module list (`trailMetricsAppModules`) as the application, then loads [FakeEdges.module] on top. It is
 * loaded after `initKoin` returns, not inside its declaration: `initKoin` loads `data`'s modules after the
 * declaration's, so a definition given there would be overridden by the real one. Nothing is resolved in between (no
 * definition is created at start), so every singleton is built on the fakes.
 *
 * [after] stops this graph and starts the real one again exactly as the application does, so the tests that run
 * after it in the same process (`LiveSessionRule`, the notification tests) get the real graph. It runs whatever
 * the test's outcome; a [before] that fails once Koin is stopped restores the real graph itself, because JUnit
 * calls no [after] then.
 *
 * The test closes its Activity before [after] runs (an `ActivityScenario` in `use`), so no ViewModel built on the
 * fakes outlives the test.
 *
 * Known limit: `stopKoin` closes nothing the stopped graph opened. Its coroutine scopes keep running, and its Room
 * database stays open, so after [after] the process holds two `RoomDatabase` instances on the same file. One seam test
 * per run is harmless; before adding many, close the stopped graph's database or start the seam in its own process.
 */
class FakeEdgesRule(seededActivities: List<ActivityRecord> = emptyList()) : ExternalResource() {

    val edges = FakeEdges(seededActivities)

    private val application: Application = ApplicationProvider.getApplicationContext()

    override fun before() {
        discardLiveSession()
        stopKoin()
        var started = false
        try {
            initKoin {
                androidContext(application)
                allowOverride(true)
                modules(trailMetricsAppModules)
            }.modules(edges.module)
            started = true
        } finally {
            if (!started) restoreRealGraph()
        }
    }

    override fun after() {
        restoreRealGraph()
    }

    private fun discardLiveSession() {
        val manager: TrackingSessionManager = GlobalContext.get().get()
        if (manager.currentState.value !is TrackingState.Idle) {
            runBlocking { manager.discard() }
        }
    }

    /** As `TrailMetricsApplication.onCreate`: the same `initKoin` call and module list, then the warm-up. */
    private fun restoreRealGraph() {
        stopKoin()
        val koin = initKoin {
            androidContext(application)
            modules(trailMetricsAppModules)
        }.koin
        warmUpFirstScreens(koin)
    }
}
