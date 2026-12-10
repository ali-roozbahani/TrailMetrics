package dev.roozbahani.trailmetrics

import android.app.Application
import dev.roozbahani.trailmetrics.core.ui.perf.FirstMapFrameTrace
import dev.roozbahani.trailmetrics.di.appModule
import dev.roozbahani.trailmetrics.feature.history.di.historyUiModule
import dev.roozbahani.trailmetrics.feature.route.di.routeModule
import dev.roozbahani.trailmetrics.feature.tracking.di.trackingUiModule
import dev.roozbahani.trailmetrics.shared.di.initKoin
import org.koin.android.ext.koin.androidContext
import org.koin.core.module.Module

class TrailMetricsApplication : Application() {
    override fun onCreate() {
        // first_map_frame_ms begins here (docs/performance/android-first-map-frame.md).
        FirstMapFrameTrace.begin()
        super.onCreate()
        installDebugStrictMode(applicationInfo)
        installCrashReportingCheck(this)
        val koin = initKoin {
            androidContext(this@TrailMetricsApplication)
            modules(trailMetricsAppModules)
        }.koin
        warmUpFirstScreens(koin)
    }
}

/**
 * The app's own Koin modules, given to `initKoin`. One list, so the Android UI-test seam (`androidTest`,
 * `FakeEdgesRule`) starts the same graph as the application.
 */
internal val trailMetricsAppModules: List<Module> = listOf(appModule, routeModule, trackingUiModule, historyUiModule)
