package dev.roozbahani.trailmetrics.seam

import android.app.Application
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.directions.DirectionsRepositoryImpl
import dev.roozbahani.trailmetrics.data.local.database.TrailMetricsDatabase
import dev.roozbahani.trailmetrics.data.local.repository.ActivityHistoryRepositoryImpl
import dev.roozbahani.trailmetrics.data.local.repository.RouteDraftStoreImpl
import dev.roozbahani.trailmetrics.data.local.repository.TrackingSessionStoreImpl
import dev.roozbahani.trailmetrics.data.location.AndroidCompassRepositoryImpl
import dev.roozbahani.trailmetrics.data.location.AndroidLocationRepositoryImpl
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.route.RouteDraftStore
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import dev.roozbahani.trailmetrics.shared.di.initKoin
import dev.roozbahani.trailmetrics.trailMetricsAppModules
import dev.roozbahani.trailmetrics.warmUpFirstScreens
import kotlinx.coroutines.runBlocking
import org.junit.rules.ExternalResource
import org.koin.android.ext.koin.androidContext
import org.koin.core.context.GlobalContext
import org.koin.core.context.stopKoin
import kotlin.reflect.KClass

/**
 * The Android UI-test launch seam: for one test, the app's real Koin graph with fakes only at its edges
 * ([FakeEdges]: location, compass, directions, storage). Opt-in per test; its one production part is the module list
 * it shares with the application, `trailMetricsAppModules`.
 *
 * `TrailMetricsApplication.onCreate` has already started the real graph and warmed it up when a test runs, so a
 * singleton built there would keep a real edge: overriding after the start is not safe. [before] therefore ends any
 * live session through the real graph's `TrackingSessionManager`, stops Koin and starts the graph again with the same
 * `initKoin` and module list (`trailMetricsAppModules`) as the application, then loads [FakeEdges.module] on top. It is
 * loaded after `initKoin` returns, not inside its declaration: `initKoin` loads `data`'s modules after the
 * declaration's, so a definition given there would be overridden by the real one. Nothing is resolved in between (no
 * definition is created at start), so every singleton is built on the fakes.
 *
 * [after] stops this graph and starts the real one again exactly as the application does, then checks that each edge
 * resolves to its production class again ([assertRealEdges]), so the tests that run after it in the same process
 * (`LiveSessionRule`, the notification tests) get the real graph. It runs whatever the test's outcome; a [before] that
 * fails once Koin is stopped restores the real graph itself, because JUnit calls no [after] then. Before each stop, the
 * running graph's Room database is closed, so the process never holds two instances on one file.
 *
 * The test closes its Activity before [after] runs (an `ActivityScenario` in `use`), so no ViewModel built on the
 * fakes outlives the test.
 */
class FakeEdgesRule(seededActivities: List<ActivityRecord> = emptyList()) : ExternalResource() {

    val edges = FakeEdges(seededActivities)

    private val application: Application = ApplicationProvider.getApplicationContext()

    override fun before() {
        discardLiveSession()
        closeDatabase()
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
        assertRealEdges()
    }

    private fun discardLiveSession() {
        val manager: TrackingSessionManager = GlobalContext.get().get()
        if (manager.currentState.value !is TrackingState.Idle) {
            runBlocking { manager.discard() }
        }
    }

    /**
     * Closes the running graph's Room database before the graph is stopped: `stopKoin` closes nothing, and the next
     * graph opens its own instance on the same file. `getOrNull` builds the database if the graph never did, which
     * opens and closes it; harmless.
     */
    private fun closeDatabase() {
        GlobalContext.getOrNull()?.getOrNull<TrailMetricsDatabase>()?.close()
    }

    /**
     * The proof that the tests after this one get the real graph: each edge [FakeEdges] replaces resolves to its
     * production class again. A restore that was skipped or that kept an override fails here, naming the binding.
     */
    private fun assertRealEdges() {
        val koin = GlobalContext.get()
        assertResolvesTo<LocationRepository>(koin.get(), AndroidLocationRepositoryImpl::class)
        assertResolvesTo<CompassRepository>(koin.get(), AndroidCompassRepositoryImpl::class)
        assertResolvesTo<DirectionsRepository>(koin.get(), DirectionsRepositoryImpl::class)
        assertResolvesTo<ActivityHistoryRepository>(koin.get(), ActivityHistoryRepositoryImpl::class)
        assertResolvesTo<TrackingSessionStore>(koin.get(), TrackingSessionStoreImpl::class)
        assertResolvesTo<RouteDraftStore>(koin.get(), RouteDraftStoreImpl::class)
    }

    private inline fun <reified T : Any> assertResolvesTo(actual: T, production: KClass<out T>) {
        if (!production.isInstance(actual)) {
            throw AssertionError(
                "after the seam test, ${T::class.simpleName} resolves to ${actual::class.qualifiedName}, not to " +
                    "${production.qualifiedName}: the real graph was not restored"
            )
        }
    }

    /** As `TrailMetricsApplication.onCreate`: the same `initKoin` call and module list, then the warm-up. */
    private fun restoreRealGraph() {
        closeDatabase()
        stopKoin()
        val koin = initKoin {
            androidContext(application)
            modules(trailMetricsAppModules)
        }.koin
        warmUpFirstScreens(koin)
    }
}
