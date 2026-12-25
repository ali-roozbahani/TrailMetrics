package dev.roozbahani.trailmetrics.uitest

// UI-TEST SUPPORT ONLY. This package lets the iOS UI tests (iosApp/TrailMetricsUITests) start
// the app on in-memory Kotlin fakes instead of GPS, the Directions API, the Room database and
// the user defaults, scripted per scenario by [UiTestScenario]. Production code, Kotlin or
// Swift, must not use it.
//
// It lives in the module shared-uitest, never in shared: this module builds a test-only variant
// of TrailMetricsShared.xcframework (the same Swift module, the same API plus this package), and
// only UI-test builds link that variant (ADR-002, "Amendment"). Normal Debug and Release builds
// link shared's own framework, which contains none of this.
//
// The entry is called only from the Swift call site in the app's composition root,
// `TrailMetricsApp.init()`, compiled only in the Debug-UITest build configuration
// (`#if UITEST_SEAM`), in place of `doInitKoinIos()` when a UI test passes
// `-uiTestScenario <name>`.
//
// A scenario on the production session store ([UiTestScenario.productionSessionStore]) keeps the
// session in the Room database instead, and one on the production route-draft store
// ([UiTestScenario.productionRouteDraftStore]) keeps the route plan there; one on the production theme repository
// ([UiTestScenario.productionThemeMode]) keeps the theme in the user defaults. So they outlive the process; every
// other binding that [uiTestOverrideModule] replaces stays a fake.
//
// Only three declarations are visible to Swift: [doInitKoinIosForUiTest], [UiTestScenario] and
// [UiTestControls]. Everything else in the package is internal or private. Nothing suspend and
// no Flow is visible to Swift, so no `@Throws` is declared for Swift here.

import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.route.RouteDraftStore
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import dev.roozbahani.trailmetrics.shared.di.initKoin
import org.koin.core.context.loadKoinModules
import org.koin.mp.KoinPlatform
import platform.Foundation.NSUserDefaults

/**
 * Starts Koin for an iOS UI test: the production modules through [initKoin], then the fakes of
 * [scenario] through [loadKoinModules], so the fakes replace the production bindings.
 *
 * Never pass the fakes through `initKoin { modules(...) }`: its declaration runs before the
 * production modules, which then replace the fakes again.
 *
 * A scenario with a [UiTestScenario.productionSessionStore], a [UiTestScenario.productionRouteDraftStore] or a
 * [UiTestScenario.productionThemeMode] gets the production store or repository, resolved from the production modules
 * before the fakes replace its binding.
 *
 * Returns the controls of this launch. Each call after `stopKoin()` builds fresh fakes, fresh
 * counters and an unreleased gate.
 */
fun doInitKoinIosForUiTest(scenario: UiTestScenario): UiTestControls {
    val controls = UiTestControls(scenario)
    initKoin()
    // Resolved before the override replaces its binding, and only for a scenario on the production session
    // store: the others must not create the Room database.
    val productionSessionStore = scenario.productionSessionStore?.let {
        KoinPlatform.getKoin().get<TrackingSessionStore>()
    }
    val productionRouteDraftStore = scenario.productionRouteDraftStore?.let {
        KoinPlatform.getKoin().get<RouteDraftStore>()
    }
    val productionThemeModeRepository = scenario.productionThemeMode?.let { use ->
        // Before the repository exists: creating it starts its first read.
        if (use == UiTestProductionThemeMode.Cleared) clearStoredThemeMode()
        KoinPlatform.getKoin().get<ThemeModeRepository>()
    }
    loadKoinModules(
        uiTestOverrideModule(
            scenario,
            controls,
            productionSessionStore,
            productionRouteDraftStore,
            productionThemeModeRepository
        )
    )
    return controls
}

private fun clearStoredThemeMode() = NSUserDefaults.standardUserDefaults.removeObjectForKey(STORED_THEME_MODE_KEY)

// Repeats the key ThemeModeRepositoryImpl stores the theme under; UiTestThemeModeTest fails when the two differ.
private const val STORED_THEME_MODE_KEY = "theme_mode"
